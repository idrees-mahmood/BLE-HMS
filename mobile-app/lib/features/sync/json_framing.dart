/// Byte-level framing helper for the BLE rx pipeline.
///
/// The transport delivers a raw, unframed stream of bytes that happens to
/// be a sequence of top-level JSON objects, possibly chunked at arbitrary
/// MTU-sized boundaries. We need to re-extract whole objects from a
/// rolling buffer.
///
/// **Resync invariant.** A previous run shipped a depth-counting parser
/// that worked when the stream was perfectly aligned, but had no way to
/// recover from misalignment — once a stray `}` appeared before the first
/// `{` (which happens any time the 16 KB overflow safety-net trims
/// mid-message), the depth counter shifted by -1 permanently and the
/// buffer grew without ever decoding another message. This implementation
/// skips every byte before the first `{` and only begins depth tracking
/// from there, so a misaligned prefix is dropped instead of corrupting
/// state.
class JsonObjectFrame {
  /// Inclusive byte offset of the opening `{` of the object.
  final int start;

  /// Exclusive byte offset just past the closing `}` of the object.
  final int end;

  const JsonObjectFrame(this.start, this.end);
}

/// Locate the first complete top-level JSON object inside [bytes].
///
/// - Bytes before the first `{` are treated as garbage and skipped.
/// - String literals are tracked so embedded `{`/`}` characters do not
///   confuse the boundary detector.
/// - Backslash escapes inside strings are honoured.
///
/// Returns null if no complete object is present yet (caller should keep
/// accumulating bytes and try again later).
JsonObjectFrame? findFirstJsonObject(List<int> bytes) {
  var depth = 0;
  var startIdx = -1;
  var inString = false;
  var escape = false;

  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];

    if (escape) {
      escape = false;
      continue;
    }
    if (inString) {
      if (b == 0x5C) {
        escape = true; // backslash
      } else if (b == 0x22) {
        inString = false; // closing quote
      }
      continue;
    }

    // Outside a string. Only switch on `{`, `}`, and `"` — and only
    // start tracking strings/braces meaningfully once we've seen the
    // first `{`. Anything before that is garbage and is dropped.
    if (b == 0x7B) {
      // opening brace
      if (startIdx < 0) {
        startIdx = i;
        depth = 0;
      }
      depth++;
    } else if (b == 0x7D) {
      // closing brace — only meaningful inside an in-flight object
      if (startIdx >= 0) {
        depth--;
        if (depth == 0) {
          return JsonObjectFrame(startIdx, i + 1);
        }
      }
      // else: stray `}` in pre-`{` garbage. Ignore.
    } else if (b == 0x22) {
      // opening quote — only relevant inside an in-flight object
      if (startIdx >= 0) {
        inString = true;
      }
    }
  }
  return null;
}
