import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// Base class for all Abstract Syntax Tree (AST) nodes in Markdown.
///
/// Equality and [hashCode] ignore [start] and [stop] source offsets.
@immutable
sealed class MarkdownNode {
  /// Const constructor for subclasses.
  const new({this.start, this.stop});

  /// The character offset where this node starts in the source, if tracked.
  final int? start;

  /// The character offset where this node stops in the source, if tracked.
  final int? stop;

  /// Dispatches to [visitor] based on concrete node type.
  R accept<R>(MarkdownVisitor<R> visitor);
}

/// The root node of a Markdown document containing top-level [blocks].
final class DocumentNode extends MarkdownNode {
  /// Creates a [DocumentNode].
  const new(this.blocks, {super.start, super.stop});

  /// The list of block-level elements in this document.
  final List<BlockNode> blocks;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitDocument(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DocumentNode &&
          const ListEquality<BlockNode>().equals(blocks, other.blocks);

  @override
  int get hashCode => const ListEquality<BlockNode>().hash(blocks);

  @override
  String toString() => 'DocumentNode($blocks)';
}

/// Base class for all block-level Markdown elements.
sealed class BlockNode extends MarkdownNode {
  /// Const constructor for subclasses.
  const new({super.start, super.stop});
}

/// An ATX heading with a [level] (1-6) and [content].
final class HeadingNode extends BlockNode {
  /// Creates a [HeadingNode].
  const new(this.level, this.content, {super.start, super.stop});

  /// The heading depth, from 1 (`#`) to 6 (`######`).
  final int level;

  /// The inline content inside this heading.
  final InlineNode content;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitHeading(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HeadingNode && level == other.level && content == other.content;

  @override
  int get hashCode => Object.hash(level, content);

  @override
  String toString() => 'HeadingNode(level: $level, content: $content)';
}

/// A standard text paragraph block containing inline [content].
final class ParagraphNode extends BlockNode {
  /// Creates a [ParagraphNode].
  const new(this.content, {super.start, super.stop});

  /// The inline content inside this paragraph.
  final InlineNode content;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitParagraph(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParagraphNode && content == other.content;

  @override
  int get hashCode => content.hashCode;

  @override
  String toString() => 'ParagraphNode($content)';
}

/// A blockquote (`>`) containing nested block-level [children].
final class BlockquoteNode extends BlockNode {
  /// Creates a [BlockquoteNode].
  const new(this.children, {super.start, super.stop});

  /// The nested block nodes inside this blockquote.
  final List<BlockNode> children;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitBlockquote(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BlockquoteNode &&
          const ListEquality<BlockNode>().equals(children, other.children);

  @override
  int get hashCode => const ListEquality<BlockNode>().hash(children);

  @override
  String toString() => 'BlockquoteNode($children)';
}

/// A code block delimited by fences (triple backticks or `~~~`), with optional language [info].
final class FencedCodeBlockNode extends BlockNode {
  /// Creates a [FencedCodeBlockNode].
  const new(this.code, {this.info, super.start, super.stop});

  /// The raw code contents.
  final String code;

  /// Optional language or metadata info string.
  final String? info;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitFencedCodeBlock(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FencedCodeBlockNode && code == other.code && info == other.info;

  @override
  int get hashCode => Object.hash(code, info);

  @override
  String toString() => 'FencedCodeBlockNode(info: $info, code: $code)';
}

/// A code block indented by 4 spaces or 1 tab.
final class IndentedCodeBlockNode extends BlockNode {
  /// Creates an [IndentedCodeBlockNode].
  const new(this.code, {super.start, super.stop});

  /// The raw code contents.
  final String code;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) =>
      visitor.visitIndentedCodeBlock(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is IndentedCodeBlockNode && code == other.code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => 'IndentedCodeBlockNode($code)';
}

/// A horizontal rule / thematic break (`---`, `***`, `___`).
final class ThematicBreakNode extends BlockNode {
  /// Creates a [ThematicBreakNode].
  const new({super.start, super.stop});

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitThematicBreak(this);

  @override
  bool operator ==(Object other) => other is ThematicBreakNode;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'ThematicBreakNode()';
}

/// An unordered bullet list (`-`, `*`, `+`).
final class BulletListNode extends BlockNode {
  /// Creates a [BulletListNode].
  const new(this.items, {this.isTight = true, super.start, super.stop});

  /// The list items.
  final List<ListItemNode> items;

  /// Whether spacing between items is tight (no `<p>` tags).
  final bool isTight;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitBulletList(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BulletListNode &&
          isTight == other.isTight &&
          const ListEquality<ListItemNode>().equals(items, other.items);

  @override
  int get hashCode =>
      Object.hash(isTight, const ListEquality<ListItemNode>().hash(items));

  @override
  String toString() => 'BulletListNode(isTight: $isTight, items: $items)';
}

/// An ordered enumerated list (`1.`, `2.`).
final class OrderedListNode extends BlockNode {
  /// Creates an [OrderedListNode].
  const new(
    this.items, {
    this.startNumber = 1,
    this.isTight = true,
    super.start,
    super.stop,
  });

  /// The list items.
  final List<ListItemNode> items;

  /// The starting integer number.
  final int startNumber;

  /// Whether spacing between items is tight.
  final bool isTight;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitOrderedList(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OrderedListNode &&
          startNumber == other.startNumber &&
          isTight == other.isTight &&
          const ListEquality<ListItemNode>().equals(items, other.items);

  @override
  int get hashCode => Object.hash(
    startNumber,
    isTight,
    const ListEquality<ListItemNode>().hash(items),
  );

  @override
  String toString() =>
      'OrderedListNode(start: $startNumber, isTight: $isTight, items: $items)';
}

/// An individual item inside an ordered or bullet list.
final class ListItemNode extends BlockNode {
  /// Creates a [ListItemNode].
  const new(
    this.children, {
    this.isTask,
    this.isChecked,
    super.start,
    super.stop,
  });

  /// The block-level contents of this list item.
  final List<BlockNode> children;

  /// Whether this item is a GFM task list checkbox item.
  final bool? isTask;

  /// If this is a task item, whether it is checked (`[x]`).
  final bool? isChecked;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitListItem(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ListItemNode &&
          isTask == other.isTask &&
          isChecked == other.isChecked &&
          const ListEquality<BlockNode>().equals(children, other.children);

  @override
  int get hashCode => Object.hash(
    isTask,
    isChecked,
    const ListEquality<BlockNode>().hash(children),
  );

  @override
  String toString() =>
      'ListItemNode(task: $isTask, checked: $isChecked, children: $children)';
}

/// Column text alignment in a Markdown table.
/// Horizontal alignment of a GFM table column.
enum TableAlignment {
  /// No explicit alignment specified.
  none,

  /// Left-aligned (`:---`).
  left,

  /// Center-aligned (`:---:`).
  center,

  /// Right-aligned (`---:`).
  right,
}

/// A GFM table with rows and column alignments.
final class TableNode extends BlockNode {
  /// Creates a [TableNode].
  const new(this.rows, this.alignments, {super.start, super.stop});

  /// All rows in the table, where the first row is typically the header.
  final List<TableRowNode> rows;

  /// The column alignments.
  final List<TableAlignment> alignments;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitTable(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TableNode &&
          const ListEquality<TableRowNode>().equals(rows, other.rows) &&
          const ListEquality<TableAlignment>().equals(
            alignments,
            other.alignments,
          );

  @override
  int get hashCode => Object.hash(
    const ListEquality<TableRowNode>().hash(rows),
    const ListEquality<TableAlignment>().hash(alignments),
  );

  @override
  String toString() => 'TableNode(rows: $rows, alignments: $alignments)';
}

/// A row inside a [TableNode].
final class TableRowNode extends BlockNode {
  /// Creates a [TableRowNode].
  const new(this.cells, {this.isHeader = false, super.start, super.stop});

  /// The cells in this row.
  final List<TableCellNode> cells;

  /// Whether this row represents the header row (`<th>`).
  final bool isHeader;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitTableRow(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TableRowNode &&
          isHeader == other.isHeader &&
          const ListEquality<TableCellNode>().equals(cells, other.cells);

  @override
  int get hashCode =>
      Object.hash(isHeader, const ListEquality<TableCellNode>().hash(cells));

  @override
  String toString() => 'TableRowNode(isHeader: $isHeader, cells: $cells)';
}

/// An individual cell inside a [TableRowNode].
final class TableCellNode extends BlockNode {
  /// Creates a [TableCellNode].
  const new(this.content, {super.start, super.stop});

  /// The inline content inside this cell.
  final InlineNode content;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitTableCell(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TableCellNode && content == other.content;

  @override
  int get hashCode => content.hashCode;

  @override
  String toString() => 'TableCellNode($content)';
}

/// Raw block-level HTML.
///
/// Provided for AST completeness and rendering; not currently emitted by
/// `MarkdownBlockGrammar`.
final class HtmlBlockNode extends BlockNode {
  /// Creates a [HtmlBlockNode].
  const new(this.rawHtml, {super.start, super.stop});

  /// The raw HTML string.
  final String rawHtml;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitHtmlBlock(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HtmlBlockNode && rawHtml == other.rawHtml;

  @override
  int get hashCode => rawHtml.hashCode;

  @override
  String toString() => 'HtmlBlockNode($rawHtml)';
}

/// A link reference definition block (`[label]: url "title"`).
final class LinkReferenceDefinitionNode extends BlockNode {
  /// Creates a [LinkReferenceDefinitionNode].
  const new(this.label, this.url, {this.title, super.start, super.stop});

  /// The reference label case-folded for matching.
  final String label;

  /// The target destination URL.
  final String url;

  /// Optional link title.
  final String? title;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) =>
      visitor.visitLinkReferenceDefinition(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkReferenceDefinitionNode &&
          label == other.label &&
          url == other.url &&
          title == other.title;

  @override
  int get hashCode => Object.hash(label, url, title);

  @override
  String toString() =>
      'LinkReferenceDefinitionNode(label: $label, url: $url, title: $title)';
}

/// Base class for all inline Markdown elements.
sealed class InlineNode extends MarkdownNode {
  /// Const constructor for subclasses.
  const new({super.start, super.stop});
}

/// Plain literal text.
final class TextNode extends InlineNode {
  /// Creates a [TextNode].
  const new(this.text, {super.start, super.stop});

  /// The text content.
  final String text;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitText(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is TextNode && text == other.text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'TextNode("$text")';
}

/// Emphasis (`*text*` or `_text_`).
final class EmphasisNode extends InlineNode {
  /// Creates an [EmphasisNode].
  const new(this.child, {super.start, super.stop});

  /// The emphasized content.
  final InlineNode child;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitEmphasis(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is EmphasisNode && child == other.child;

  @override
  int get hashCode => child.hashCode;

  @override
  String toString() => 'EmphasisNode($child)';
}

/// Strong emphasis (`**text**` or `__text__`).
final class StrongNode extends InlineNode {
  /// Creates a [StrongNode].
  const new(this.child, {super.start, super.stop});

  /// The strongly emphasized content.
  final InlineNode child;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitStrong(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is StrongNode && child == other.child;

  @override
  int get hashCode => child.hashCode;

  @override
  String toString() => 'StrongNode($child)';
}

/// GFM strikethrough (`~~text~~`).
final class StrikethroughNode extends InlineNode {
  /// Creates a [StrikethroughNode].
  const new(this.child, {super.start, super.stop});

  /// The struck-through content.
  final InlineNode child;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitStrikethrough(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StrikethroughNode && child == other.child;

  @override
  int get hashCode => child.hashCode;

  @override
  String toString() => 'StrikethroughNode($child)';
}

/// Inline code span (`` `code` ``).
final class CodeSpanNode extends InlineNode {
  /// Creates a [CodeSpanNode].
  const new(this.code, {super.start, super.stop});

  /// The literal code text inside the span.
  final String code;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitCodeSpan(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CodeSpanNode && code == other.code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => 'CodeSpanNode("$code")';
}

/// A hyperlink (`[text](url "title")`).
final class LinkNode extends InlineNode {
  /// Creates a [LinkNode].
  const new(this.text, this.url, {this.title, super.start, super.stop});

  /// The link text or nested inline nodes.
  final InlineNode text;

  /// The destination URL.
  final String url;

  /// Optional link title.
  final String? title;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitLink(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkNode &&
          text == other.text &&
          url == other.url &&
          title == other.title;

  @override
  int get hashCode => Object.hash(text, url, title);

  @override
  String toString() => 'LinkNode(text: $text, url: $url, title: $title)';
}

/// An embedded image (`![alt](url "title")`).
final class ImageNode extends InlineNode {
  /// Creates an [ImageNode].
  const new(this.alt, this.url, {this.title, super.start, super.stop});

  /// The image alt text or nested inline nodes.
  final InlineNode alt;

  /// The image source URL.
  final String url;

  /// Optional image title.
  final String? title;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitImage(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImageNode &&
          alt == other.alt &&
          url == other.url &&
          title == other.title;

  @override
  int get hashCode => Object.hash(alt, url, title);

  @override
  String toString() => 'ImageNode(alt: $alt, url: $url, title: $title)';
}

/// An automatic link (`<https://example.com>` or `<user@domain.com>`).
final class AutolinkNode extends InlineNode {
  /// Creates an [AutolinkNode].
  const new(this.url, {this.isEmail = false, super.start, super.stop});

  /// The linked URL or email address.
  final String url;

  /// Whether this is an email address autolink.
  final bool isEmail;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitAutolink(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AutolinkNode && url == other.url && isEmail == other.isEmail;

  @override
  int get hashCode => Object.hash(url, isEmail);

  @override
  String toString() => 'AutolinkNode(url: $url, isEmail: $isEmail)';
}

/// A line break, either a hard break (`<br />`) or soft break (`\n`).
final class LineBreakNode extends InlineNode {
  /// Creates a [LineBreakNode].
  const new({this.isHard = false, super.start, super.stop});

  /// Whether this is a hard line break (created with 2 trailing spaces or `\`).
  final bool isHard;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitLineBreak(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LineBreakNode && isHard == other.isHard;

  @override
  int get hashCode => isHard.hashCode;

  @override
  String toString() => 'LineBreakNode(isHard: $isHard)';
}

/// A composite sequence of consecutive [children] inline nodes.
final class CompositeInlineNode extends InlineNode {
  /// Creates a [CompositeInlineNode].
  const new(this.children, {super.start, super.stop});

  /// The sequence of inline nodes.
  final List<InlineNode> children;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitCompositeInline(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeInlineNode &&
          const ListEquality<InlineNode>().equals(children, other.children);

  @override
  int get hashCode => const ListEquality<InlineNode>().hash(children);

  @override
  String toString() => 'CompositeInlineNode($children)';
}

/// Raw inline HTML element (`<span>`, `<code>`, etc.).
final class RawHtmlInlineNode extends InlineNode {
  /// Creates a [RawHtmlInlineNode].
  const new(this.rawHtml, {super.start, super.stop});

  /// The raw HTML string.
  final String rawHtml;

  @override
  R accept<R>(MarkdownVisitor<R> visitor) => visitor.visitRawHtmlInline(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RawHtmlInlineNode && rawHtml == other.rawHtml;

  @override
  int get hashCode => rawHtml.hashCode;

  @override
  String toString() => 'RawHtmlInlineNode("$rawHtml")';
}

/// Visitor interface for traversing [MarkdownNode] trees.
abstract interface class MarkdownVisitor<R> {
  /// Visits a [DocumentNode].
  R visitDocument(DocumentNode node);

  /// Visits a [HeadingNode].
  R visitHeading(HeadingNode node);

  /// Visits a [ParagraphNode].
  R visitParagraph(ParagraphNode node);

  /// Visits a [BlockquoteNode].
  R visitBlockquote(BlockquoteNode node);

  /// Visits a [FencedCodeBlockNode].
  R visitFencedCodeBlock(FencedCodeBlockNode node);

  /// Visits an [IndentedCodeBlockNode].
  R visitIndentedCodeBlock(IndentedCodeBlockNode node);

  /// Visits a [ThematicBreakNode].
  R visitThematicBreak(ThematicBreakNode node);

  /// Visits a [BulletListNode].
  R visitBulletList(BulletListNode node);

  /// Visits an [OrderedListNode].
  R visitOrderedList(OrderedListNode node);

  /// Visits a [ListItemNode].
  R visitListItem(ListItemNode node);

  /// Visits a [TableNode].
  R visitTable(TableNode node);

  /// Visits a [TableRowNode].
  R visitTableRow(TableRowNode node);

  /// Visits a [TableCellNode].
  R visitTableCell(TableCellNode node);

  /// Visits a [HtmlBlockNode].
  R visitHtmlBlock(HtmlBlockNode node);

  /// Visits a [LinkReferenceDefinitionNode].
  R visitLinkReferenceDefinition(LinkReferenceDefinitionNode node);

  /// Visits a [TextNode].
  R visitText(TextNode node);

  /// Visits an [EmphasisNode].
  R visitEmphasis(EmphasisNode node);

  /// Visits a [StrongNode].
  R visitStrong(StrongNode node);

  /// Visits a [StrikethroughNode].
  R visitStrikethrough(StrikethroughNode node);

  /// Visits a [CodeSpanNode].
  R visitCodeSpan(CodeSpanNode node);

  /// Visits a [LinkNode].
  R visitLink(LinkNode node);

  /// Visits an [ImageNode].
  R visitImage(ImageNode node);

  /// Visits an [AutolinkNode].
  R visitAutolink(AutolinkNode node);

  /// Visits a [LineBreakNode].
  R visitLineBreak(LineBreakNode node);

  /// Visits a [CompositeInlineNode].
  R visitCompositeInline(CompositeInlineNode node);

  /// Visits a [RawHtmlInlineNode].
  R visitRawHtmlInline(RawHtmlInlineNode node);
}
