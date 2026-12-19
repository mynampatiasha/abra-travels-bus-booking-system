import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_theme/shared_theme.dart';

/// One page of the side menu, as the top search (Ctrl K) lists it.
///
/// The list is built from the side menu itself, after its permission checks,
/// so a new menu page shows up here by itself and a page the person may not
/// open never does.
class ShellPageEntry {
  const ShellPageEntry({
    required this.title,
    required this.group,
    required this.path,
    required this.icon,
    this.keywords = const <String>[],
  });

  final String title;

  /// The menu group the page sits in, e.g. "Sales setup".
  final String group;
  final String path;
  final IconData icon;

  /// Other words people use for the page ("price" for Fares).
  final List<String> keywords;

  /// "Group › Page", or the page alone when they are the same word.
  String get breadcrumb =>
      group.isEmpty || group.toLowerCase() == title.toLowerCase()
      ? title
      : '$group › $title';
}

/// "SALES SETUP" → "Sales setup": menu headings are capitals in the sidebar.
String shellGroupLabel(String label) {
  final trimmed = label.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed != trimmed.toUpperCase()) return trimmed;
  final lower = trimmed.toLowerCase();
  return lower[0].toUpperCase() + lower.substring(1);
}

List<String> _words(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'), ' ')
    .split(' ')
    .where((w) => w.isNotEmpty)
    .toList();

/// The pages that match [query], best first: the title starting with it,
/// then a title word, then the group or another word for the page. Every
/// word typed must match ("sales fare" finds Sales setup › Fares).
List<ShellPageEntry> searchShellPages(
  List<ShellPageEntry> pages,
  String query, {
  int limit = 8,
}) {
  final tokens = _words(query);
  if (tokens.isEmpty) return const <ShellPageEntry>[];
  final scored = <(int, int, ShellPageEntry)>[];
  for (var i = 0; i < pages.length; i++) {
    final page = pages[i];
    final title = page.title.toLowerCase();
    final titleWords = _words(page.title);
    final otherWords = <String>[
      ..._words(page.group),
      for (final k in page.keywords) ..._words(k),
    ];
    bool hits(String token, List<String> words) => words.any(
      (w) =>
          w.startsWith(token) ||
          // "prices" still finds "price", "fares" still finds "fare"
          (token.length > 3 && token.endsWith('s') &&
              w.startsWith(token.substring(0, token.length - 1))),
    );
    var matchesAll = true;
    var onlyTitle = true;
    for (final token in tokens) {
      if (hits(token, titleWords) || title.contains(token)) continue;
      if (hits(token, otherWords)) {
        onlyTitle = false;
        continue;
      }
      matchesAll = false;
      break;
    }
    if (!matchesAll) continue;
    final whole = tokens.join(' ');
    final score = title.startsWith(whole)
        ? 0
        : onlyTitle
        ? 1
        : 2;
    scored.add((score, i, page));
  }
  scored.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  return <ShellPageEntry>[for (final s in scored.take(limit)) s.$3];
}

/// Arrow keys move through the results, Esc closes the search. Enter is the
/// text field's own submit (also the phone keyboard's search key).
class ShellSearchKeys extends StatelessWidget {
  const ShellSearchKeys({
    required this.onMove,
    required this.onClose,
    required this.child,
    super.key,
  });

  /// -1 for up, +1 for down.
  final ValueChanged<int> onMove;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => onMove(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => onMove(-1),
        const SingleActivator(LogicalKeyboardKey.escape): onClose,
      },
      child: child,
    );
  }
}

/// A small section heading in the search results ("Pages", "Records").
class ShellSearchHeading extends StatelessWidget {
  const ShellSearchHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
          color: isDark ? const Color(0xFF8BA2B9) : const Color(0xFF64748B),
        ),
      ),
    );
  }
}

/// One page in the search results: its icon, name and "Group › Page" path.
class ShellPageResultTile extends StatelessWidget {
  const ShellPageResultTile({
    required this.page,
    required this.highlighted,
    required this.onTap,
    super.key,
  });

  final ShellPageEntry page;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      key: ValueKey<String>('page-result-${page.path}'),
      dense: true,
      selected: highlighted,
      selectedTileColor: isDark
          ? const Color(0xFF1B2E3E)
          : AbraColors.skyContainer.withValues(alpha: 0.6),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(10)),
      ),
      leading: Container(
        padding: const EdgeInsets.all(6),
        decoration: const BoxDecoration(
          color: AbraColors.skyContainer,
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
        child: Icon(page.icon, size: 16, color: AbraColors.deepBlue),
      ),
      title: Text(
        page.title,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        page.breadcrumb,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          color: isDark ? const Color(0xFF8BA2B9) : const Color(0xFF64748B),
        ),
      ),
      trailing: Icon(
        highlighted ? Icons.keyboard_return : Icons.arrow_forward_ios,
        size: highlighted ? 16 : 12,
      ),
      onTap: onTap,
    );
  }
}

/// The search box in the dark top bar: a lighter, outlined pill with a bright
/// icon and placeholder, and the "Ctrl K" hint, so it stands out on the navy.
class ShellTopSearchBox extends StatelessWidget {
  const ShellTopSearchBox({
    required this.placeholder,
    required this.onTap,
    this.width,
    this.maxTextWidth,
    super.key,
  });

  final String placeholder;
  final VoidCallback onTap;
  final double? width;
  final double? maxTextWidth;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      placeholder,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 13,
        color: Color(0xF2FFFFFF),
        fontWeight: FontWeight.w500,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Tooltip(
        message: 'Search pages and records (Ctrl+K)',
        child: InkWell(
          key: const Key('top-search-box'),
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          child: Container(
            width: width,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.22),
              borderRadius: const BorderRadius.all(Radius.circular(10)),
              border: Border.all(color: Colors.white.withValues(alpha: 0.55)),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFF7FB8FF).withValues(alpha: 0.35),
                  blurRadius: 10,
                  spreadRadius: 0.5,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.search, size: 18, color: Colors.white),
                const SizedBox(width: 8),
                if (width != null)
                  Expanded(child: text)
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxTextWidth ?? 200),
                    child: text,
                  ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.9),
                    borderRadius: const BorderRadius.all(Radius.circular(4)),
                  ),
                  child: const Text(
                    'Ctrl K',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: AbraColors.deepBlue,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The search icon of the top bar on phones and tablets: a bright, outlined
/// button that opens the same search.
class ShellTopSearchIcon extends StatelessWidget {
  const ShellTopSearchIcon({
    required this.onPressed,
    required this.tooltip,
    super.key,
  });

  final VoidCallback onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: IconButton(
        key: const Key('top-search-icon'),
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.2),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.5)),
        ),
        icon: const Icon(Icons.search, size: 20, color: Colors.white),
      ),
    );
  }
}
