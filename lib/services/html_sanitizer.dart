// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Sanitizes untrusted Readeck article HTML before rendering and provides
/// strict origin checks so auth tokens are never leaked to third-party hosts.
class HtmlSanitizer {
  const HtmlSanitizer._();

  static const Set<String> _blockedTags = {
    'script',
    'iframe',
    'object',
    'embed',
    'applet',
    'form',
    'input',
    'button',
    'textarea',
    'select',
    'meta',
    'base',
    'link',
    'style',
  };

  /// Removes active content tags, inline JS event handlers (`on*`), and
  /// dangerous URL schemes (`javascript:`, `vbscript:`, `data:text/html`).
  /// When [stripDuplicateTitle] is provided, removes a redundant leading `<h1>`
  /// if its text matches the bookmark title already displayed in the header.
  static String sanitize(String rawHtml, {String? stripDuplicateTitle}) {
    if (rawHtml.trim().isEmpty) return '';
    final fragment = html_parser.parseFragment(rawHtml);
    _cleanNode(fragment);
    if (stripDuplicateTitle != null && stripDuplicateTitle.trim().isNotEmpty) {
      _removeDuplicateLeadingH1(fragment, stripDuplicateTitle);
    }
    return fragment.outerHtml;
  }

  static void _removeDuplicateLeadingH1(
    dom.DocumentFragment fragment,
    String title,
  ) {
    final normalizedTitle = _normalizeHeadingText(title);
    if (normalizedTitle.isEmpty) return;

    dom.Element? firstElement;
    for (final node in fragment.nodes) {
      if (node is dom.Text && node.text.trim().isEmpty) continue;
      if (node is dom.Element) {
        firstElement = node;
      }
      break;
    }
    if (firstElement == null) return;

    final h1 = (firstElement.localName ?? '').toLowerCase() == 'h1'
        ? firstElement
        : firstElement.querySelector('h1');
    if (h1 == null) return;

    // Only strip when the h1 appears at the very start of the article body.
    final leadingText = _normalizeHeadingText(firstElement.text);
    final h1Text = _normalizeHeadingText(h1.text);
    if (h1Text == normalizedTitle &&
        (identical(h1, firstElement) || leadingText.startsWith(h1Text))) {
      h1.remove();
    }
  }

  static String _normalizeHeadingText(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
  }

  static void _cleanNode(dom.Node node) {
    final children = List<dom.Node>.from(node.nodes);
    for (final child in children) {
      if (child is dom.Element) {
        final tag = (child.localName ?? '').toLowerCase();
        if (_blockedTags.contains(tag)) {
          child.remove();
          continue;
        }
        final attrKeys = List<Object>.from(child.attributes.keys);
        for (final key in attrKeys) {
          final keyStr = key.toString().toLowerCase().trim();
          final value = child.attributes[key]?.trim() ?? '';
          if (keyStr.startsWith('on') || keyStr == 'srcdoc') {
            child.attributes.remove(key);
            continue;
          }
          if ((keyStr == 'href' || keyStr == 'src' || keyStr == 'action') &&
              !isSafeUrl(value)) {
            child.attributes.remove(key);
          }
        }
        _cleanNode(child);
      }
    }
  }

  /// Returns true if a link or resource URL is safe to render or open.
  static bool isSafeUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.startsWith('#') || trimmed.startsWith('/')) return true;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('javascript:') ||
        lower.startsWith('vbscript:') ||
        lower.startsWith('file:')) {
      return false;
    }
    if (lower.startsWith('data:')) {
      return lower.startsWith('data:image/') && !lower.startsWith('data:image/svg');
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return false;
    if (!parsed.hasScheme) return true;
    return parsed.scheme == 'https' ||
        parsed.scheme == 'http' ||
        parsed.scheme == 'mailto';
  }

  /// Checks whether [targetUrl] shares the exact scheme, host, and effective
  /// port as [serverBaseUrl], preventing Authorization header leakage.
  static bool isSameOrigin(String targetUrl, String serverBaseUrl) {
    final target = Uri.tryParse(targetUrl.trim());
    final server = Uri.tryParse(serverBaseUrl.trim());
    if (target == null || server == null) return false;
    if (!target.hasScheme || !server.hasScheme) return false;
    if (target.scheme.toLowerCase() != server.scheme.toLowerCase()) return false;
    if (target.host.toLowerCase() != server.host.toLowerCase()) return false;
    return _effectivePort(target) == _effectivePort(server);
  }

  static int _effectivePort(Uri uri) {
    if (uri.hasPort) return uri.port;
    return uri.scheme.toLowerCase() == 'https' ? 443 : 80;
  }

  /// Resolves a potentially relative image/link src against the server base URL.
  static String resolveUrl(String src, String serverBaseUrl) {
    final trimmed = src.trim();
    if (trimmed.isEmpty) return '';
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && parsed.hasScheme) {
      return trimmed;
    }
    final base = Uri.tryParse(serverBaseUrl.trim());
    if (base == null) return trimmed;
    return base.resolve(trimmed).toString();
  }
}
