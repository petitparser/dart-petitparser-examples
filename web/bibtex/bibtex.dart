import 'dart:async';
import 'dart:js_interop';

import 'package:petitparser/stream.dart';
import 'package:petitparser_examples/bibtex.dart';
import 'package:web/web.dart';

import '../shared/shared.dart';

final bibSource = document.querySelector('#bib-source') as HTMLInputElement;
final loadBtn = document.querySelector('#load-btn') as HTMLButtonElement;

final loadingIndicator =
    document.querySelector('#loading-indicator') as HTMLElement;
final loadingStatus = document.querySelector('#loading-status') as HTMLElement;
final progressBar = document.querySelector('#progress-bar') as HTMLElement;
final errorBox = document.querySelector('#error-box') as HTMLElement;
final stats = document.querySelector('#stats') as HTMLElement;
final controls = document.querySelector('#controls') as HTMLElement;

final searchInput = document.querySelector('#search-input') as HTMLInputElement;
final typeFilter = document.querySelector('#type-filter') as HTMLSelectElement;
final yearFilter = document.querySelector('#year-filter') as HTMLSelectElement;
final sortOrder = document.querySelector('#sort-order') as HTMLSelectElement;

final resultsCount = document.querySelector('#results-count') as HTMLElement;
final pageInfoBottom =
    document.querySelector('#page-info-bottom') as HTMLElement;
final prevPageBottom =
    document.querySelector('#prev-page-bottom') as HTMLButtonElement;
final nextPageBottom =
    document.querySelector('#next-page-bottom') as HTMLButtonElement;

final entriesList = document.querySelector('#entries-list') as HTMLElement;

List<BibTeXEntry> allEntries = [];
List<BibTeXEntry> filteredEntries = [];
int currentPage = 1;
const int pageSize = 25;

final _yearPattern = RegExp(r'^\d{4}$');
final _safeClassPattern = RegExp(r'[^a-z0-9_-]');

int _compareCaseInsensitiveEmptyLast(String? a, String? b) {
  final left = (a ?? '').trim();
  final right = (b ?? '').trim();
  if (left.isEmpty && right.isEmpty) return 0;
  if (left.isEmpty) return 1;
  if (right.isEmpty) return -1;
  return left.toLowerCase().compareTo(right.toLowerCase());
}

void _showUrlError(String message) {
  loadingIndicator.style.display = 'none';
  errorBox.style.display = 'block';
  errorBox.textContent = message;
}

int _currentRequestId = 0;
AbortController? _activeController;

extension on JSUint8Array {
  external int get byteLength;
}

void _updateActiveExample(String currentUrl) {
  final trimmed = currentUrl.trim();
  final buttons = document.querySelectorAll('.source-selector .preset-btn');
  for (var i = 0; i < buttons.length; i++) {
    final btn = buttons.item(i) as HTMLButtonElement;
    final url = btn.getAttribute('data-url');
    btn.classList.toggle('active', url != null && url.trim() == trimmed);
  }
}

Stream<String> _streamResponse(
  Response response, {
  required int requestId,
  required void Function(int loadedBytes) onBytes,
}) async* {
  final body = response.body;
  if (body == null) {
    final text = (await response.text().toDart).toDart;
    if (requestId != _currentRequestId) return;
    onBytes(text.length);
    if (text.isNotEmpty) yield text;
    return;
  }

  final reader = body.getReader() as ReadableStreamDefaultReader;
  final decoder = TextDecoder('utf-8');
  var loadedBytes = 0;
  try {
    while (true) {
      final result = await reader.read().toDart;
      if (requestId != _currentRequestId) {
        await reader.cancel().toDart;
        return;
      }
      if (result.done) break;
      final chunk = result.value as JSUint8Array?;
      if (chunk == null) continue;
      loadedBytes += chunk.byteLength;
      onBytes(loadedBytes);
      final text = decoder.decode(chunk, TextDecodeOptions(stream: true));
      if (text.isNotEmpty) yield text;
    }
    final tail = decoder.decode();
    if (tail.isNotEmpty) yield tail;
  } finally {
    reader.releaseLock();
  }
}

Future<void> loadFromUrl(String rawUrl) async {
  final url = rawUrl.trim();
  if (url.isEmpty) {
    _showUrlError('Please enter a BibTeX database URL.');
    return;
  }

  _updateActiveExample(url);
  currentPage = 1;

  // Cancel any existing in-flight request
  _activeController?.abort();
  _activeController = null;

  final requestId = ++_currentRequestId;
  final controller = AbortController();
  _activeController = controller;

  loadingIndicator.style.display = 'block';
  loadingStatus.textContent = 'Connecting to $url...';
  progressBar.style.width = '0%';
  errorBox.style.display = 'none';
  stats.style.display = 'none';
  controls.style.display = 'none';

  final watch = Stopwatch()..start();

  try {
    final response = await window
        .fetch(url.toJS, RequestInit(signal: controller.signal))
        .toDart;
    if (requestId != _currentRequestId) return;
    if (!response.ok) {
      final statusDetail = response.statusText.isEmpty
          ? ''
          : ' ${response.statusText}';
      throw FormatException('HTTP ${response.status}$statusDetail');
    }

    final totalBytes = int.tryParse(
      response.headers.get('content-length') ?? '',
    );
    final entries = <BibTeXEntry>[];
    allEntries = [];
    filteredEntries = [];
    var loadedBytes = 0;
    var count = 0;
    var errorCount = 0;
    var firstPageShown = false;

    void updateStatus() {
      final loadedMb = (loadedBytes / (1024 * 1024)).toStringAsFixed(1);
      if (totalBytes != null && totalBytes > 0 && loadedBytes <= totalBytes) {
        final percent = ((loadedBytes / totalBytes) * 100).round();
        final totalMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
        progressBar.style.width = '$percent%';
        loadingStatus.textContent =
            'Streaming: $loadedMb MB / $totalMb MB ($percent%), $count entries...';
      } else {
        if (totalBytes != null) {
          progressBar.style.width = '100%';
        }
        loadingStatus.textContent =
            'Streaming: $loadedMb MB, $count entries...';
      }
    }

    final chunks = _streamResponse(
      response,
      requestId: requestId,
      onBytes: (bytes) {
        loadedBytes = bytes;
        updateStatus();
      },
    );

    await for (final node in chunks.parseWith(
      bibtexNodeParser,
      onError: (_) => errorCount++,
    )) {
      if (requestId != _currentRequestId) return;
      if (node is! BibTeXEntry) continue;
      entries.add(node);
      count++;
      if (!firstPageShown && count >= pageSize) {
        firstPageShown = true;
        allEntries = entries;
        populateFilters();
        applyFilters(resetPage: false);
        controls.style.display = 'block';
      }
      if (count % 200 == 0) {
        updateStatus();
      }
    }

    if (requestId != _currentRequestId) return;
    allEntries = entries;
    progressBar.style.width = '100%';
    loadingIndicator.style.display = 'none';
    final loadedMb = (loadedBytes / (1024 * 1024)).toStringAsFixed(1);
    final errorLabel = errorCount == 1 ? 'parse error' : 'parse errors';
    final errorBadge = errorCount > 0
        ? ' <span class="badge badge-warning">$errorCount $errorLabel skipped</span>'
        : '';
    stats.style.display = 'block';
    stats.innerHTML =
        'Streamed <span>$loadedMb MB</span> and parsed <span>${allEntries.length}</span> entries in <span>${watch.elapsedMilliseconds} ms</span>.$errorBadge'
            .toJS;

    populateFilters();
    applyFilters(resetPage: false);
    controls.style.display = 'block';
  } catch (e) {
    if (requestId != _currentRequestId) return;
    final detail = e is FormatException ? e.message : '$e';
    _showUrlError('Failed to load or parse: $detail');
  } finally {
    if (_activeController == controller) {
      _activeController = null;
    }
  }
}

void populateFilters() {
  final prevType = typeFilter.value;
  final prevYear = yearFilter.value;
  final types = <String>{};
  final years = <String>{};

  for (final entry in allEntries) {
    types.add(entry.type.toLowerCase());
    final year = entry['year'] ?? '';
    if (year.isNotEmpty && _yearPattern.hasMatch(year)) {
      years.add(year);
    }
  }

  // Populate types
  typeFilter.innerHTML = '<option value="">All Types</option>'.toJS;
  final sortedTypes = types.toList()..sort();
  for (final t in sortedTypes) {
    final opt = document.createElement('option') as HTMLOptionElement;
    opt.value = t;
    opt.textContent = '${t[0].toUpperCase()}${t.substring(1)}';
    typeFilter.appendChild(opt);
  }
  typeFilter.value = sortedTypes.contains(prevType) ? prevType : '';

  // Populate years
  yearFilter.innerHTML = '<option value="">All Years</option>'.toJS;
  final sortedYears = years.toList()..sort((a, b) => b.compareTo(a));
  for (final y in sortedYears) {
    final opt = document.createElement('option') as HTMLOptionElement;
    opt.value = y;
    opt.textContent = y;
    yearFilter.appendChild(opt);
  }
  yearFilter.value = sortedYears.contains(prevYear) ? prevYear : '';
}

extension on JSString {
  external JSString normalize([JSString form]);
}

final _combiningMarks = RegExp(r'[\u0300-\u036f]');
final _specialFolds = {
  'ß': 'ss',
  'æ': 'ae',
  'œ': 'oe',
  'ø': 'o',
  'ł': 'l',
  'đ': 'd',
  'ı': 'i',
};
final _specialFoldPattern = RegExp(r'[ßæœøłđı]');

String _foldDiacritics(String text) => text.toJS
    .normalize('NFD'.toJS)
    .toDart
    .replaceAll(_combiningMarks, '')
    .replaceAllMapped(_specialFoldPattern, (m) => _specialFolds[m[0]] ?? m[0]!);

void applyFilters({bool resetPage = true}) {
  final rawQuery = searchInput.value.trim();
  final normalizedQuery = normalizeFieldValue(rawQuery).toLowerCase();
  final foldedQuery = normalizedQuery.isNotEmpty
      ? _foldDiacritics(normalizedQuery)
      : '';
  final selectedType = typeFilter.value.toLowerCase();
  final selectedYear = yearFilter.value;
  final order = sortOrder.value;

  filteredEntries = allEntries.where((entry) {
    if (selectedType.isNotEmpty && entry.type.toLowerCase() != selectedType) {
      return false;
    }
    final year = entry['year'] ?? '';
    if (selectedYear.isNotEmpty && year != selectedYear) {
      return false;
    }
    if (normalizedQuery.isNotEmpty) {
      final key = entry.key.toLowerCase();
      final title = entry['title'] ?? '';
      final author = entry['author'] ?? '';
      final booktitle = entry['booktitle'] ?? '';
      final journal = entry['journal'] ?? '';
      final annote = entry['annote'] ?? '';
      final keywords = entry['keywords'] ?? '';
      final keyword = entry['keyword'] ?? '';
      final abstractText = entry['abstract'] ?? '';

      final targetText =
          '$key $title $author $booktitle $journal $annote $keywords $keyword $abstractText'
              .toLowerCase();

      final matches =
          targetText.contains(normalizedQuery) ||
          _foldDiacritics(targetText).contains(foldedQuery);
      if (!matches) return false;
    }
    return true;
  }).toList();

  // Sorting
  filteredEntries.sort((a, b) {
    switch (order) {
      case 'year-asc':
        return _compareCaseInsensitiveEmptyLast(a['year'], b['year']);
      case 'author-asc':
        return _compareCaseInsensitiveEmptyLast(a['author'], b['author']);
      case 'title-asc':
        return _compareCaseInsensitiveEmptyLast(a['title'], b['title']);
      case 'year-desc':
      default:
        return (b['year'] ?? '').compareTo(a['year'] ?? '');
    }
  });

  if (resetPage) {
    currentPage = 1;
  }
  renderPage();
}

void renderPage() {
  final total = filteredEntries.length;
  final totalPages = (total / pageSize).ceil().clamp(1, 999999);

  if (currentPage > totalPages) currentPage = totalPages;
  if (currentPage < 1) currentPage = 1;

  resultsCount.textContent = 'Found $total entries';
  final pageStr = 'Page $currentPage of $totalPages';
  pageInfoBottom.textContent = pageStr;

  prevPageBottom.disabled = currentPage <= 1;
  nextPageBottom.disabled = currentPage >= totalPages;

  entriesList.innerHTML = ''.toJS;

  if (total == 0) {
    final empty = document.createElement('div');
    empty.className = 'status-card';
    empty.textContent = 'No matching entries found.';
    entriesList.appendChild(empty);
    return;
  }

  final startIndex = (currentPage - 1) * pageSize;
  final endIndex = (startIndex + pageSize).clamp(0, total);
  final pageEntries = filteredEntries.sublist(startIndex, endIndex);

  for (final entry in pageEntries) {
    final card = document.createElement('div');
    card.className = 'entry-card';

    final typeLower = entry.type.toLowerCase();
    final title = entry['title'] ?? '';
    final author = entry['author'] ?? '';
    final year = entry['year'] ?? '';
    final journal = entry['journal'] ?? '';
    final booktitle = entry['booktitle'] ?? '';
    final publisher = entry['publisher'] ?? '';
    final school = entry['school'] ?? '';
    final institution = entry['institution'] ?? '';
    final url = entry['url'] ?? '';
    final doi = entry['doi'] ?? '';
    final effectiveUrl = url.isNotEmpty
        ? url
        : (doi.isNotEmpty
              ? (doi.startsWith('http') ? doi : 'https://doi.org/$doi')
              : '');

    final venueParts = <String>[];
    if (journal.isNotEmpty) venueParts.add(journal);
    if (booktitle.isNotEmpty) venueParts.add(booktitle);
    if (publisher.isNotEmpty) venueParts.add(publisher);
    if (school.isNotEmpty) venueParts.add(school);
    if (institution.isNotEmpty) venueParts.add(institution);
    if (year.isNotEmpty) venueParts.add(year);
    final venueStr = venueParts.join(', ');

    final header = document.createElement('div');
    header.className = 'entry-header';
    final meta = document.createElement('div');
    final badge = document.createElement('span');
    final safeType = typeLower.replaceAll(_safeClassPattern, '');
    badge.className = 'entry-badge $safeType';
    badge.textContent = entry.type;
    final citekey = document.createElement('span');
    citekey.className = 'entry-citekey';
    citekey.textContent = entry.key;
    meta.appendChild(badge);
    meta.appendChild(citekey);
    header.appendChild(meta);

    final yearBox = document.createElement('div');
    if (year.isNotEmpty) {
      final yearStrong = document.createElement('strong') as HTMLElement;
      yearStrong.style.color = '#7f8c8d';
      yearStrong.textContent = year;
      yearBox.appendChild(yearStrong);
    }
    header.appendChild(yearBox);
    card.appendChild(header);

    if (title.isNotEmpty) {
      final titleEl = document.createElement('div');
      titleEl.className = 'entry-title';
      titleEl.textContent = title;
      card.appendChild(titleEl);
    }

    if (author.isNotEmpty) {
      final authorEl = document.createElement('div');
      authorEl.className = 'entry-authors';
      authorEl.textContent = author;
      card.appendChild(authorEl);
    }

    if (venueStr.isNotEmpty) {
      final venueEl = document.createElement('div');
      venueEl.className = 'entry-venue';
      venueEl.textContent = venueStr;
      card.appendChild(venueEl);
    }

    final actions = document.createElement('div');
    actions.className = 'entry-actions';

    final toggleBtn = document.createElement('button');
    toggleBtn.className = 'button button-outline button-sm';
    toggleBtn.textContent = 'Show BibTeX';

    final copyBtn = document.createElement('button');
    copyBtn.className = 'button button-outline button-sm';
    copyBtn.textContent = 'Copy';

    actions.appendChild(toggleBtn);
    actions.appendChild(copyBtn);

    final parsedUrl = effectiveUrl.isNotEmpty
        ? Uri.tryParse(effectiveUrl)
        : null;
    if (parsedUrl != null &&
        (parsedUrl.scheme == 'http' || parsedUrl.scheme == 'https')) {
      final link = document.createElement('a') as HTMLAnchorElement;
      link.className = 'url-link';
      link.href = parsedUrl.toString();
      link.target = '_blank';
      link.rel = 'noopener noreferrer';
      link.textContent = url.isNotEmpty ? 'PDF / Link ↗' : 'DOI ↗';
      actions.appendChild(link);
    }
    card.appendChild(actions);

    final rawBib = document.createElement('div') as HTMLDivElement;
    rawBib.className = 'raw-bibtex';
    rawBib.textContent = entry.toString();
    card.appendChild(rawBib);

    toggleBtn.onClick.listen((_) {
      if (rawBib.style.display == 'block') {
        rawBib.style.display = 'none';
        toggleBtn.textContent = 'Show BibTeX';
      } else {
        rawBib.style.display = 'block';
        toggleBtn.textContent = 'Hide BibTeX';
      }
    });

    copyBtn.onClick.listen((_) async {
      try {
        await window.navigator.clipboard.writeText(entry.toString()).toDart;
        copyBtn.textContent = 'Copied!';
      } catch (_) {
        copyBtn.textContent = 'Copy failed';
      }
      window.setTimeout(
        (() {
          copyBtn.textContent = 'Copy';
        }).toJS,
        1500.toJS,
      );
    });

    entriesList.appendChild(card);
  }
}

void main() {
  initShared();

  loadBtn.onClick.listen((_) => loadFromUrl(bibSource.value));

  bibSource.onKeyDown.listen((KeyboardEvent event) {
    if (event.key == 'Enter') {
      event.preventDefault();
      loadFromUrl(bibSource.value);
    }
  });

  bibSource.onInput.listen((_) => _updateActiveExample(bibSource.value.trim()));

  final exampleButtons = document.querySelectorAll(
    '.source-selector .preset-btn',
  );
  for (var i = 0; i < exampleButtons.length; i++) {
    final btn = exampleButtons.item(i) as HTMLButtonElement;
    btn.onClick.listen((_) {
      final url = btn.getAttribute('data-url');
      if (url != null && url.isNotEmpty) {
        bibSource.value = url;
        loadFromUrl(url);
      }
    });
  }

  searchInput.onInput.listen((_) => applyFilters());
  typeFilter.onChange.listen((_) => applyFilters());
  yearFilter.onChange.listen((_) => applyFilters());
  sortOrder.onChange.listen((_) => applyFilters());

  prevPageBottom.onClick.listen((_) {
    if (currentPage > 1) {
      currentPage--;
      renderPage();
      window.scrollTo(0.toJS, 0);
    }
  });

  nextPageBottom.onClick.listen((_) {
    currentPage++;
    renderPage();
    window.scrollTo(0.toJS, 0);
  });

  // Download and parse default bibliography on startup
  loadFromUrl(bibSource.value);
}
