import 'dart:js_interop';

import 'package:more/collection.dart';
import 'package:web/web.dart';
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';
import 'package:xml/xpath.dart';

import '../shared/shared.dart';

final xmlInput = document.querySelector('#xml-input') as HTMLTextAreaElement;
final xpathInput = document.querySelector('#xpath-input') as HTMLInputElement;
final xpathError = document.querySelector('#xpath-error') as HTMLElement;
final domPretty = document.querySelector('#dom-pretty') as HTMLInputElement;
final saxOutput = document.querySelector('#sax-output') as HTMLElement;
final domOutput = document.querySelector('#dom-output') as HTMLElement;
final xpathOutput = document.querySelector('#xpath-output') as HTMLElement;

var _updateToken = 0;

Element appendString(Element element, String object) {
  object
      .split('\n')
      .where((data) => data.trim().isNotEmpty)
      .map<Node>((data) => document.createTextNode(data))
      .separatedBy(() => document.createElement('br'))
      .forEach((node) => element.append(node));
  return element;
}

void appendLine(Element target, String? data, {Iterable<String>? classes}) {
  final element = document.createElement('div');
  if (classes != null) element.classList.value = classes.join(' ');
  element.append(document.createTextNode(data.toString()));
  target.append(element);
}

void appendSax(String type, [String? first, String? second]) {
  final element = document.createElement('div');
  element.append(appendString(document.createElement('span'), type));
  element.append(appendString(document.createElement('span'), first ?? ''));
  element.append(appendString(document.createElement('span'), second ?? ''));
  saxOutput.append(element);
}

void update() {
  final token = ++_updateToken;

  // Clear the output
  domOutput.textContent = '';
  saxOutput.textContent = '';
  xpathOutput.textContent = '';
  xpathError.textContent = '';
  xpathError.style.display = 'none';

  void reportXmlError(Object error) {
    if (token != _updateToken) return;
    final message = error.toString();
    if (domOutput.querySelector('.error') == null) {
      domOutput.textContent = '';
      appendLine(domOutput, message, classes: ['error']);
    }
    if (saxOutput.querySelector('.error') == null) {
      appendLine(saxOutput, message, classes: ['error']);
    }
    xpathOutput.textContent = '';
  }

  // Process the XML event stream
  final eventStream = Stream.value(xmlInput.value)
      .toXmlEvents(withNamespace: true)
      .tapEachEvent(
        onCDATA: (event) {
          if (token == _updateToken) appendSax('CDATA', event.value);
        },
        onComment: (event) {
          if (token == _updateToken) appendSax('Comment', event.value);
        },
        onDeclaration: (event) {
          if (token == _updateToken) {
            appendSax(
              'Declaration',
              event.attributes
                  .map((attr) => '${attr.name}=${attr.value}')
                  .join('\n'),
            );
          }
        },
        onDoctype: (event) {
          if (token == _updateToken) {
            appendSax('Doctype', event.name, event.externalId?.toString());
          }
        },
        onEndElement: (event) {
          if (token == _updateToken) appendSax('End Element', event.name);
        },
        onProcessing: (event) {
          if (token == _updateToken) {
            appendSax('Processing', event.target, event.value);
          }
        },
        onStartElement: (event) {
          if (token == _updateToken) {
            appendSax(
              'Element${event.isSelfClosing ? ' (self-closing)' : ''}',
              event.name,
              event.attributes
                  .map((attr) => '${attr.name}=${attr.value}')
                  .join('\n'),
            );
          }
        },
        onText: (event) {
          if (token == _updateToken && event.value.trim().isNotEmpty) {
            appendSax('Text', event.value);
          }
        },
      )
      .handleError((Object error) => reportXmlError(error));

  // Process the DOM stream
  eventStream.toXmlNodes().flatten().toList().then((elements) {
    if (token != _updateToken) return;
    final doc = XmlDocument(elements);
    doc.normalize();
    updateDom(doc);
  }, onError: (Object error) => reportXmlError(error));
}

void updateDom(XmlDocument xmlDocument) {
  // If desired, pretty print the document.
  if (domPretty.checked) {
    try {
      xmlDocument = XmlDocument.parse(xmlDocument.toXmlString(pretty: true));
    } on XmlException {
      // Keep the unformatted document when multi-root or empty fragments cannot re-parse.
    }
  }
  // Find the XPath matches.
  late final List<XPathItem> results;
  try {
    results = xmlDocument.xpathEvaluate(xpathInput.value).toList();
    xpathError.textContent = '';
    xpathError.style.display = 'none';
  } on Object catch (error) {
    results = const [];
    xpathError.textContent = error.toString();
    xpathError.style.display = 'inline-block';
  }
  // Collect matched XmlNodes from XPath evaluation results.
  final matches = <XmlNode>{
    for (final result in results)
      if (result is XPathNode) result.node,
  };
  // Render the highlighted document.
  HighlightWriter(HtmlBuffer(domOutput), matches).visit(xmlDocument);
  // Render the XPath results.
  updateXPath(results);
}

void updateXPath(List<XPathItem> results) {
  if (results.isEmpty) {
    xpathOutput.innerHTML = '<p class="stats">No matches.</p>'.toJS;
    return;
  }
  final summary = document.createElement('p');
  summary.className = 'stats';
  final count = results.length;
  summary.innerHTML =
      '<span>$count</span> ${count == 1 ? 'match' : 'matches'}'.toJS;

  final list = document.createElement('ol');
  for (final result in results) {
    final element = document.createElement('li');
    element.appendChild(document.createTextNode(result.toString()));
    list.appendChild(element);
  }
  xpathOutput.replaceChildren(summary);
  xpathOutput.appendChild(list);
}

void selectDom(MouseEvent event) {
  for (
    var node = event.target as Node?;
    node != null && node != domOutput;
    node = node.parentNode
  ) {
    if (node.isA<HTMLElement>()) {
      final element = node as HTMLElement;
      final path = element.getAttribute('title');
      if (path != null && path.isNotEmpty) {
        xpathInput.value = path;
        update();
        break;
      }
    }
  }
}

const xmlPresets = {
  'books': (
    xml: '''<?xml version="1.0"?>
<bookshelf>
  <book>
    <title lang="en" pages="328" year="1949">Nineteen Eighty-Four</title>
    <author>George Orwell</author>
  </book>
  <book>
    <title lang="en" pages="234" year="1951">The Catcher in the Rye</title>
    <author>J. D. Salinger</author>
  </book>
  <book>
    <title lang="de" year="2005">
      Die Vermessung der Welt
    </title>
    <author>Daniel Kehlmann</author><publisher>Rowohlt</publisher>
  </book>
</bookshelf>''',
    xpath: '//book[title/@lang="en"]/author/text()',
  ),
  'store': (
    xml: '''<?xml version="1.0" encoding="UTF-8"?>
<store name="Tech Depot">
  <category name="Laptops">
    <item id="101" stock="15">
      <name>Pro Laptop 15"</name>
      <price currency="USD">1299.99</price>
    </item>
    <item id="102" stock="0">
      <name>Air Ultrabook 13"</name>
      <price currency="USD">999.00</price>
    </item>
  </category>
  <category name="Accessories">
    <item id="201" stock="42">
      <name>Wireless Mouse</name>
      <price currency="USD">29.99</price>
    </item>
  </category>
</store>''',
    xpath: '//item[@stock > 0 and price < 1000]/name/text()',
  ),
  'svg': (
    xml: '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="100" height="100">
  <circle cx="50" cy="50" r="40" stroke="green" stroke-width="4" fill="yellow" />
  <rect x="20" y="20" width="30" height="30" fill="blue" id="rect1" />
  <text x="50" y="55" font-size="12" text-anchor="middle" fill="red">PetitParser</text>
</svg>''',
    xpath: '//@fill',
  ),
  'xpath31': (
    xml: '''<?xml version="1.0"?>
<bookshelf>
  <book>
    <title lang="en" pages="328" year="1949">Nineteen Eighty-Four</title>
    <author>George Orwell</author>
  </book>
  <book>
    <title lang="en" pages="234" year="1951">The Catcher in the Rye</title>
    <author>J. D. Salinger</author>
  </book>
  <book>
    <title lang="de" year="2005">
      Die Vermessung der Welt
    </title>
    <author>Daniel Kehlmann</author><publisher>Rowohlt</publisher>
  </book>
</bookshelf>''',
    xpath: '//book/author/text() => sort() => string-join(", ")',
  ),
};

void loadPreset(String key) {
  final data = xmlPresets[key];
  if (data != null) {
    xmlInput.value = data.xml;
    xpathInput.value = data.xpath;
    update();
  }
}

class HtmlBuffer implements StringSink {
  new(Element root) {
    stack.add(root);
  }

  final List<Node> stack = [];

  void nest(Map<String, String?> attributes, void Function() function) {
    final element = document.createElement('span');
    for (final MapEntry(:key, :value) in attributes.entries) {
      if (value != null && value.isNotEmpty) {
        element.setAttribute(key, value);
      }
    }
    stack.last.appendChild(element);
    stack.add(element);
    function();
    stack.removeLast();
  }

  @override
  void write(Object? object) {
    object
        .toString()
        .split('\n')
        .map<Node>((data) => document.createTextNode(data))
        .separatedBy(() => document.createElement('br'))
        .forEach((node) => stack.last.appendChild(node));
  }

  @override
  void writeAll(Iterable objects, [String separator = ""]) =>
      throw UnimplementedError();

  @override
  void writeCharCode(int charCode) => throw UnimplementedError();

  @override
  void writeln([Object? object = ""]) => throw UnimplementedError();
}

class HighlightWriter extends XmlWriter {
  new(this.htmlBuffer, this.matches) : super(htmlBuffer);

  final HtmlBuffer htmlBuffer;

  final Set<XmlNode> matches;

  @override
  void visit(XmlHasVisitor node) => htmlBuffer.nest({
    'class': matches.contains(node) ? 'selection' : null,
    'title': node is XmlNode ? node.xpathGenerate() : null,
  }, () => super.visit(node));
}

void main() {
  initShared();

  final btnBooks =
      document.querySelector('#preset-books') as HTMLButtonElement?;
  final btnStore =
      document.querySelector('#preset-store') as HTMLButtonElement?;
  final btnSvg = document.querySelector('#preset-svg') as HTMLButtonElement?;
  final btnXpath31 =
      document.querySelector('#preset-xpath31') as HTMLButtonElement?;

  btnBooks?.onClick.listen((_) => loadPreset('books'));
  btnStore?.onClick.listen((_) => loadPreset('store'));
  btnSvg?.onClick.listen((_) => loadPreset('svg'));
  btnXpath31?.onClick.listen((_) => loadPreset('xpath31'));

  xmlInput.onInput.listen((event) => update());
  xpathInput.onInput.listen((event) => update());
  domPretty.onInput.listen((event) => update());
  domOutput.onClick.listen(selectDom);
  update();
}
