// Standalone unit tests for Linux pure C++ input-sharing helpers (no X11 needed).

#include "linux_input_utils.h"

#include <cassert>
#include <iostream>
#include <string>
#include <vector>

using desktop_input_sharing::FormatFileUriList;
using desktop_input_sharing::IsAtSelectedEdge;
using desktop_input_sharing::IsX11Session;
using desktop_input_sharing::LinuxRect;
using desktop_input_sharing::ParkPoint;
using desktop_input_sharing::ParseAllowedPrefix;
using desktop_input_sharing::ParseFileUriList;

/// Verifies X11 vs Wayland session detection fails closed.
void TestSessionDetection() {
  assert(IsX11Session("x11", ":0"));
  assert(IsX11Session("", ":1"));
  assert(!IsX11Session("wayland", ":0"));
  assert(!IsX11Session("Wayland", ":0"));
  assert(!IsX11Session("x11", ""));
  assert(!IsX11Session("x11", nullptr));
}

/// Verifies aligned IPv4 CIDR parsing rejects host bits and short prefixes.
void TestCidrParsing() {
  const auto ok = ParseAllowedPrefix("192.168.1.0/24");
  assert(ok.has_value());
  assert(ok->second == 24);
  assert(!ParseAllowedPrefix("192.168.1.1/24").has_value());
  assert(!ParseAllowedPrefix("10.0.0.0/7").has_value());
  assert(!ParseAllowedPrefix("bad").has_value());
}

/// Verifies file URI-list encoding/decoding round-trip and host filtering.
void TestUriList() {
  const std::vector<std::string> paths = {"/tmp/hello world.txt", "/tmp/a%b.png"};
  const std::string encoded = FormatFileUriList(paths);
  const auto decoded = ParseFileUriList(encoded + "# comment\r\nhttp://evil/x\r\n");
  assert(decoded.size() == 2);
  assert(decoded[0] == "/tmp/hello world.txt");
  assert(decoded[1] == "/tmp/a%b.png");
  const auto local = ParseFileUriList("file://localhost/tmp/ok.txt\r\n");
  assert(local.size() == 1 && local[0] == "/tmp/ok.txt");
}

/// Verifies monitor edge detection and safe parking coordinates.
void TestGeometry() {
  const LinuxRect rect{0, 0, 1920, 1080};
  assert(IsAtSelectedEdge(0, 500, rect, 0));
  assert(IsAtSelectedEdge(1919, 500, rect, 1));
  assert(IsAtSelectedEdge(500, 0, rect, 2));
  assert(IsAtSelectedEdge(500, 1079, rect, 3));
  assert(!IsAtSelectedEdge(960, 540, rect, 1));
  const auto [px, py] = ParkPoint(rect, 1);
  assert(px > 0 && px < 1919 && py == 540);
}

int main() {
  TestSessionDetection();
  TestCidrParsing();
  TestUriList();
  TestGeometry();
  std::cout << "linux_input_utils_test passed\n";
  return 0;
}
