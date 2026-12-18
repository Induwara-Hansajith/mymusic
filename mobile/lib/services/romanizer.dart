// Phonetic Indic transliterator (Singlish, Tanglish, Hinglish) for offline & instant sub-line lyric romanization.

class IndicRomanizer {
  static const Map<int, String> _sinhalaVowels = {
    0x0D85: 'a', 0x0D86: 'aa', 0x0D87: 'ae', 0x0D88: 'aee', 0x0D89: 'i', 0x0D8A: 'ii',
    0x0D8B: 'u', 0x0D8C: 'uu', 0x0D8D: 'ri', 0x0D8E: 'rii', 0x0D91: 'e', 0x0D92: 'ee',
    0x0D93: 'ai', 0x0D94: 'o', 0x0D95: 'oo', 0x0D96: 'au',
  };

  static const Map<int, String> _sinhalaCons = {
    0x0D9A: 'k', 0x0D9B: 'kh', 0x0D9C: 'g', 0x0D9D: 'gh', 0x0D9E: 'ng', 0x0D9F: 'ng',
    0x0DA0: 'ch', 0x0DA1: 'chh', 0x0DA2: 'j', 0x0DA3: 'jh', 0x0DA4: 'ny', 0x0DA5: 'j', 0x0DA6: 'nj',
    0x0DA7: 't', 0x0DA8: 'th', 0x0DA9: 'd', 0x0DAA: 'dh', 0x0DAB: 'n', 0x0DAC: 'nd',
    0x0DAD: 'th', 0x0DAE: 'th', 0x0DAF: 'd', 0x0DB0: 'dh', 0x0DB1: 'n', 0x0DB3: 'nd',
    0x0DB4: 'p', 0x0DB5: 'ph', 0x0DB6: 'b', 0x0DB7: 'bh', 0x0DB8: 'm', 0x0DB9: 'mb',
    0x0DBA: 'y', 0x0DBB: 'r', 0x0DBD: 'l', 0x0DC0: 'w', 0x0DC1: 'sh', 0x0DC2: 'sh',
    0x0DC3: 's', 0x0DC4: 'h', 0x0DC5: 'l', 0x0DC6: 'f',
  };

  static const Map<int, String> _sinhalaMatras = {
    0x0DCF: 'aa', 0x0DD0: 'ae', 0x0DD1: 'aee', 0x0DD2: 'i', 0x0DD3: 'ii',
    0x0DD4: 'u', 0x0DD6: 'uu', 0x0DD8: 'ri', 0x0DD9: 'e', 0x0DDA: 'ee',
    0x0DDB: 'ai', 0x0DDC: 'o', 0x0DDD: 'oo', 0x0DDE: 'au', 0x0DDF: 'lu',
  };

  static const Map<int, String> _tamilVowels = {
    0x0B85: 'a', 0x0B86: 'aa', 0x0B87: 'i', 0x0B88: 'ii', 0x0B89: 'u', 0x0B8A: 'uu',
    0x0B8E: 'e', 0x0B8F: 'ee', 0x0B90: 'ai', 0x0B92: 'o', 0x0B93: 'oo', 0x0B94: 'au',
  };

  static const Map<int, String> _tamilCons = {
    0x0B95: 'k', 0x0B99: 'ng', 0x0B9A: 'ch', 0x0B9C: 'j', 0x0B9E: 'ny', 0x0B9F: 't',
    0x0BA3: 'n', 0x0BA4: 'th', 0x0BA8: 'n', 0x0BA9: 'n', 0x0BAA: 'p', 0x0BAE: 'm',
    0x0BAF: 'y', 0x0BB0: 'r', 0x0BB1: 'r', 0x0BB2: 'l', 0x0BB3: 'l', 0x0BB4: 'zh',
    0x0BB5: 'v', 0x0BB6: 'sh', 0x0BB7: 'sh', 0x0BB8: 's', 0x0BB9: 'h',
  };

  static const Map<int, String> _tamilMatras = {
    0x0BBE: 'aa', 0x0BBF: 'i', 0x0BC0: 'ii', 0x0BC1: 'u', 0x0BC2: 'uu',
    0x0BC6: 'e', 0x0BC7: 'ee', 0x0BC8: 'ai', 0x0BCA: 'o', 0x0BCB: 'oo', 0x0BCC: 'au',
  };

  static const Map<int, String> _hindiVowels = {
    0x0905: 'a', 0x0906: 'aa', 0x0907: 'i', 0x0908: 'ii', 0x0909: 'u', 0x090A: 'uu',
    0x090B: 'ri', 0x090F: 'e', 0x0910: 'ai', 0x0913: 'o', 0x0914: 'au',
  };

  static const Map<int, String> _hindiCons = {
    0x0915: 'k', 0x0916: 'kh', 0x0917: 'g', 0x0918: 'gh', 0x0919: 'ng',
    0x091A: 'ch', 0x091B: 'chh', 0x091C: 'j', 0x091D: 'jh', 0x091E: 'ny',
    0x091F: 't', 0x0920: 'th', 0x0921: 'd', 0x0922: 'dh', 0x0923: 'n',
    0x0924: 't', 0x0925: 'th', 0x0926: 'd', 0x0927: 'dh', 0x0928: 'n', 0x0929: 'n',
    0x092A: 'p', 0x092B: 'ph', 0x092C: 'b', 0x092D: 'bh', 0x092E: 'm',
    0x092F: 'y', 0x0930: 'r', 0x0931: 'r', 0x0932: 'l', 0x0933: 'l', 0x0935: 'v',
    0x0936: 'sh', 0x0937: 'sh', 0x0938: 's', 0x0939: 'h',
    0x0958: 'q', 0x0959: 'kh', 0x095A: 'gh', 0x095B: 'z', 0x095C: 'r', 0x095D: 'rh', 0x095E: 'f',
  };

  static const Map<int, String> _hindiMatras = {
    0x093E: 'aa', 0x093F: 'i', 0x0940: 'ii', 0x0941: 'u', 0x0942: 'uu',
    0x0943: 'ri', 0x0947: 'e', 0x0948: 'ai', 0x094B: 'o', 0x094C: 'au',
  };

  static bool hasIndicScript(String text) {
    for (final cp in text.runes) {
      if ((cp >= 0x0D80 && cp <= 0x0DFF) ||
          (cp >= 0x0B80 && cp <= 0x0BFF) ||
          (cp >= 0x0900 && cp <= 0x097F)) {
        return true;
      }
    }
    return false;
  }

  static String romanizeWord(String word) {
    final cps = word.runes.toList();
    final buf = StringBuffer();
    for (int i = 0; i < cps.length; i++) {
      final cp = cps[i];
      final next = i + 1 < cps.length ? cps[i + 1] : 0;

      if (_sinhalaVowels.containsKey(cp)) {
        buf.write(_sinhalaVowels[cp]);
        continue;
      }
      if (_sinhalaCons.containsKey(cp)) {
        buf.write(_sinhalaCons[cp]);
        if (next == 0x0DCA) {
          i++;
          if (i + 1 < cps.length && cps[i + 1] == 0x200D) i++;
        } else if (_sinhalaMatras.containsKey(next)) {
          buf.write(_sinhalaMatras[next]);
          i++;
        } else if (next != 0x200D) {
          buf.write('a');
        }
        continue;
      }
      if (cp == 0x0D82 || cp == 0x0D81) {
        buf.write('ng');
        continue;
      }
      if (cp == 0x0D83) {
        buf.write('h');
        continue;
      }

      if (_tamilVowels.containsKey(cp)) {
        buf.write(_tamilVowels[cp]);
        continue;
      }
      if (_tamilCons.containsKey(cp)) {
        buf.write(_tamilCons[cp]);
        if (next == 0x0BCD) {
          i++;
        } else if (_tamilMatras.containsKey(next)) {
          buf.write(_tamilMatras[next]);
          i++;
        } else {
          buf.write('a');
        }
        continue;
      }
      if (cp == 0x0B82 || cp == 0x0B83) {
        buf.write('h');
        continue;
      }

      if (_hindiVowels.containsKey(cp)) {
        buf.write(_hindiVowels[cp]);
        continue;
      }
      if (_hindiCons.containsKey(cp)) {
        buf.write(_hindiCons[cp]);
        int j = i + 1;
        if (j < cps.length && cps[j] == 0x093C) j++;
        final after = j < cps.length ? cps[j] : 0;
        if (after == 0x094D) {
          i = j;
        } else if (_hindiMatras.containsKey(after)) {
          buf.write(_hindiMatras[after]);
          i = j;
        } else {
          if (j < cps.length) buf.write('a');
          i = j - 1;
        }
        continue;
      }
      if (cp == 0x0901 || cp == 0x0902) {
        buf.write('n');
        continue;
      }
      if (cp == 0x0903) {
        buf.write('h');
        continue;
      }
      if (cp != 0x200C && cp != 0x200D) {
        buf.writeCharCode(cp);
      }
    }
    return buf.toString();
  }

  static String romanizeText(String text) {
    final s = text.trim();
    if (s.isEmpty || !hasIndicScript(s)) return '';
    return s
        .split('\n')
        .map((line) => line
            .trim()
            .split(RegExp(r'\s+'))
            .where((tok) => tok.isNotEmpty)
            .map(romanizeWord)
            .join(' '))
        .join('\n')
        .trim();
  }
}
