// Stub for dart:html to avoid compilation errors on mobile
class Blob {
  Blob(List<dynamic> bytes, [dynamic options]);
}

class Url {
  static String createObjectUrlFromBlob(dynamic blob) => '';
  static void revokeObjectUrl(String url) {}
}

class AnchorElement {
  String? href;
  dynamic get style => _StubStyle();
  String? download;
  void click() {}
}

class _StubStyle {
  String? display;
}

class Document {
  DocumentBody? get body => DocumentBody();
  dynamic createElement(String tag) => AnchorElement();
}

class DocumentBody {
  dynamic get children => _StubList();
}

class _StubList {
  void add(dynamic item) {}
  void remove(dynamic item) {}
}

final document = Document();
