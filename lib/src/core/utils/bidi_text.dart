/// Keeps Latin runs whole inside Arabic text that people typed themselves.
///
/// A kitchen's description, a dish name, a note — free text that mixes an
/// Arabic sentence with a file name, a handle, a URL or "45g". Left bare, the
/// bidi algorithm lays the Latin run out right to left around its neighbours:
/// "أُنشئ بـ seed_test_vendor.js." came out with the full stop and the "بـ"
/// on the wrong sides of the name.
///
/// Every run of Latin letters and digits (with the joiners that belong inside
/// one: _ . @ / : + -) is wrapped in a left-to-right isolate (U+2066 … U+2069).
/// A trailing full stop or comma is left outside the isolate, where it
/// belongs to the Arabic sentence. Text with no Latin in it comes back
/// unchanged; text that is all Latin simply gets one isolate.
String isolateLatinRuns(String text) {
  if (text.isEmpty) return text;
  return text.replaceAllMapped(
    _latinRun,
    (m) => '\u2066${m[0]}\u2069',
  );
}

final _latinRun = RegExp(
  r'[A-Za-z0-9](?:[A-Za-z0-9_.@/:+\-]*[A-Za-z0-9])?',
);
