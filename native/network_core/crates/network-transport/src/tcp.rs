use crate::TransportError;
use std::io::{ErrorKind, IoSlice};
use std::net::SocketAddr;
use tokio::io::{AsyncReadExt, AsyncWrite, AsyncWriteExt};
use tokio::net::{tcp, TcpSocket, TcpStream};

/// Maximum logical TCP frame accepted by the generic transport.
pub const MAX_STREAM_FRAME_BYTES: usize = 4 * 1024 * 1024;

/// TCP transport with a fixed four-byte big-endian length prefix.
pub struct TcpTransport {
    stream: TcpStream,
}

pub(crate) struct TcpReader {
    stream: tcp::OwnedReadHalf,
}

pub(crate) struct TcpWriter {
    stream: tcp::OwnedWriteHalf,
}

impl TcpTransport {
    pub async fn connect(local: SocketAddr, peer: SocketAddr) -> Result<Self, TransportError> {
        let stream = if local.ip().is_unspecified() && local.port() == 0 {
            TcpStream::connect(peer).await?
        } else {
            let socket = if peer.is_ipv4() {
                TcpSocket::new_v4()?
            } else {
                TcpSocket::new_v6()?
            };
            socket.bind(local)?;
            socket.connect(peer).await?
        };
        Ok(Self::from_stream(stream))
    }

    pub fn from_stream(stream: TcpStream) -> Self {
        // Small interactive frames must not wait for the previous frame's ACK.
        // Keep an otherwise usable stream if the platform rejects this hint.
        let _ = stream.set_nodelay(true);
        Self { stream }
    }

    /// Physical remote socket address, including for an accepted connection.
    pub fn peer_addr(&self) -> Result<SocketAddr, TransportError> {
        Ok(self.stream.peer_addr()?)
    }

    pub(crate) fn into_split(self) -> (TcpReader, TcpWriter) {
        let (reader, writer) = self.stream.into_split();
        (TcpReader { stream: reader }, TcpWriter { stream: writer })
    }

    pub async fn send_frame(&mut self, payload: &[u8]) -> Result<usize, TransportError> {
        write_frame(&mut self.stream, payload).await
    }

    pub async fn recv_frame(&mut self) -> Result<Vec<u8>, TransportError> {
        let length = self.stream.read_u32().await.map_err(TransportError::Io)? as usize;
        if length > MAX_STREAM_FRAME_BYTES {
            return Err(TransportError::FrameTooLarge);
        }
        let mut payload = vec![0u8; length];
        self.stream.read_exact(&mut payload).await?;
        Ok(payload)
    }

    pub async fn close(&mut self) -> Result<(), TransportError> {
        self.stream.shutdown().await.map_err(TransportError::Io)
    }
}

// Submit the prefix and payload together without copying large frames.
async fn write_frame<W: AsyncWrite + Unpin>(
    writer: &mut W,
    payload: &[u8],
) -> Result<usize, TransportError> {
    if payload.len() > MAX_STREAM_FRAME_BYTES {
        return Err(TransportError::FrameTooLarge);
    }
    let prefix = (payload.len() as u32).to_be_bytes();
    let mut slices = [IoSlice::new(&prefix), IoSlice::new(payload)];
    let mut remaining = &mut slices[..];
    while !remaining.is_empty() {
        let written = writer.write_vectored(remaining).await?;
        if written == 0 {
            return Err(std::io::Error::from(ErrorKind::WriteZero).into());
        }
        IoSlice::advance_slices(&mut remaining, written);
    }
    Ok(payload.len())
}

impl TcpReader {
    pub(crate) async fn recv_frame(&mut self) -> Result<Vec<u8>, TransportError> {
        let length = self.stream.read_u32().await.map_err(TransportError::Io)? as usize;
        if length > MAX_STREAM_FRAME_BYTES {
            return Err(TransportError::FrameTooLarge);
        }
        let mut payload = vec![0u8; length];
        self.stream.read_exact(&mut payload).await?;
        Ok(payload)
    }
}

impl TcpWriter {
    pub(crate) async fn send_frame(&mut self, payload: &[u8]) -> Result<usize, TransportError> {
        write_frame(&mut self.stream, payload).await
    }

    pub(crate) async fn close(&mut self) -> Result<(), TransportError> {
        self.stream.shutdown().await.map_err(TransportError::Io)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::net::TcpListener;

    #[tokio::test]
    async fn both_ends_send_small_frames_without_waiting_for_an_ack() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let mut client =
            TcpTransport::connect("0.0.0.0:0".parse().unwrap(), listener.local_addr().unwrap())
                .await
                .unwrap();
        let server = TcpTransport::from_stream(listener.accept().await.unwrap().0);
        let (mut reader, mut writer) = server.into_split();
        assert!(client.stream.nodelay().unwrap());
        assert!(writer.stream.as_ref().nodelay().unwrap());

        for frame in [&b"move"[..], b"", b"release"] {
            assert_eq!(client.send_frame(frame).await.unwrap(), frame.len());
            assert_eq!(reader.recv_frame().await.unwrap(), frame);
            assert_eq!(writer.send_frame(frame).await.unwrap(), frame.len());
            assert_eq!(client.recv_frame().await.unwrap(), frame);
        }
        writer.close().await.unwrap();
        client.close().await.unwrap();
    }

    #[tokio::test]
    async fn vectored_frames_handle_short_writes_without_losing_boundaries() {
        for capacity in [1, 3, 4, 5, 8, 64] {
            let (mut tx, mut rx) = tokio::io::duplex(capacity);
            let mut received = [0; 12];
            let ((), read) = tokio::join!(
                async {
                    assert_eq!(write_frame(&mut tx, b"move").await.unwrap(), 4);
                    assert_eq!(write_frame(&mut tx, &[]).await.unwrap(), 0);
                },
                rx.read_exact(&mut received)
            );
            read.unwrap();
            assert_eq!(&received, b"\0\0\0\x04move\0\0\0\0");
        }
    }

    #[tokio::test]
    async fn frame_size_is_checked_before_writing_any_bytes() {
        let mut output = Vec::new();
        let data = vec![42; MAX_STREAM_FRAME_BYTES + 1];
        assert!(matches!(
            write_frame(&mut output, &data).await,
            Err(TransportError::FrameTooLarge)
        ));
        assert!(output.is_empty());
        write_frame(&mut output, &data[1..]).await.unwrap();
        assert_eq!(&output[..4], &(MAX_STREAM_FRAME_BYTES as u32).to_be_bytes());
        assert_eq!(&output[4..], &data[1..]);
    }
}
