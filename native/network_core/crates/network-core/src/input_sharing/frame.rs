//! Fixed-width, typed records. No text, clipboard, commands, or unbounded payloads.

pub(crate) const REQUEST: i32 = 1;
pub(crate) const ACCEPT: i32 = 2;
pub(crate) const HEARTBEAT: i32 = 3;
pub(crate) const ENTER: i32 = 4;
pub(crate) const ENTERED: i32 = 5;
pub(crate) const LEAVE: i32 = 6;
pub(crate) const MOVE: i32 = 7;
pub(crate) const BUTTON: i32 = 8;
pub(crate) const SCROLL: i32 = 9;
pub(crate) const KEY: i32 = 10;
pub(crate) const STOP: i32 = 11;
// These controls are consumed by the transport, never by the input injector.
pub(super) const ADDRESS: i32 = 14;
pub(super) const JOIN: i32 = 15;
pub(super) const DRAIN: i32 = 16;
pub(super) const COMMIT: i32 = 17;

#[derive(Clone, Copy, Eq, PartialEq)]
pub struct Frame([i32; 5]);

/// Does not expose input values if an assertion or diagnostic formats a frame.
impl std::fmt::Debug for Frame {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str("Frame(<redacted>)")
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct InvalidFrame;

impl TryFrom<[i32; 5]> for Frame {
    type Error = InvalidFrame;

    fn try_from(words: [i32; 5]) -> Result<Self, Self::Error> {
        let [kind, generation, a, b, c] = words;
        let bounded = |value| (-4096..=4096).contains(&value);
        let transition = |value| (0..=1).contains(&value);
        let control = matches!(kind, HEARTBEAT | STOP) && [generation, a, b, c] == [0; 4];
        let hello = matches!(kind, REQUEST | ACCEPT)
            && generation == 0
            && matches!(a, 1 | 2)
            && b == 0
            && c == 0;
        let promotion = match kind {
            ADDRESS => (generation != 0 || a != 0) && b != 0 && (1..=65535).contains(&c),
            JOIN => (generation != 0 || a != 0) && b == 0 && c == 0,
            DRAIN | COMMIT => (1..=65535).contains(&generation) && [a, b, c] == [0; 3],
            _ => false,
        };
        if promotion
            || control
            || hello
            || (generation > 0
                && match kind {
                    ENTER => (0..=3).contains(&a) && (0..=65535).contains(&b) && c == 0,
                    ENTERED => [a, b, c] == [0; 3],
                    LEAVE => (0..=65536).contains(&a) && b == 0 && c == 0,
                    MOVE | SCROLL => bounded(a) && bounded(b) && c == 0,
                    BUTTON => (1..=5).contains(&a) && transition(b) && c == 0,
                    KEY => (4..=0x73).contains(&a) || (0xe0..=0xe7).contains(&a),
                    _ => false,
                }
                && (kind != KEY || (transition(b) && c == 0)))
        {
            Ok(Self(words))
        } else {
            Err(InvalidFrame)
        }
    }
}

impl Frame {
    pub const BYTE_COUNT: usize = 20;

    pub fn encode(self) -> [u8; Self::BYTE_COUNT] {
        let mut bytes = [0; Self::BYTE_COUNT];
        for (word, field) in self.0.into_iter().zip(bytes.chunks_exact_mut(4)) {
            field.copy_from_slice(&word.to_be_bytes());
        }
        bytes
    }

    pub fn decode(bytes: &[u8]) -> Result<Self, InvalidFrame> {
        if bytes.len() != Self::BYTE_COUNT {
            return Err(InvalidFrame);
        }
        let mut words = [0; 5];
        for (word, field) in words.iter_mut().zip(bytes.chunks_exact(4)) {
            *word = i32::from_be_bytes(field.try_into().map_err(|_| InvalidFrame)?);
        }
        Self::try_from(words)
    }

    pub fn words(self) -> [i32; 5] {
        self.0
    }
}
