// Phonetic Indic transliterator (Singlish, Tanglish, Hinglish) for offline & instant sub-line lyric romanization.

const SINHALA_VOWELS = {
  0x0D85: 'a', 0x0D86: 'aa', 0x0D87: 'ae', 0x0D88: 'aee', 0x0D89: 'i', 0x0D8A: 'ii',
  0x0D8B: 'u', 0x0D8C: 'uu', 0x0D8D: 'ri', 0x0D8E: 'rii', 0x0D91: 'e', 0x0D92: 'ee',
  0x0D93: 'ai', 0x0D94: 'o', 0x0D95: 'oo', 0x0D96: 'au'
};

const SINHALA_CONS = {
  0x0D9A: 'k', 0x0D9B: 'kh', 0x0D9C: 'g', 0x0D9D: 'gh', 0x0D9E: 'ng', 0x0D9F: 'ng',
  0x0DA0: 'ch', 0x0DA1: 'chh', 0x0DA2: 'j', 0x0DA3: 'jh', 0x0DA4: 'ny', 0x0DA5: 'j', 0x0DA6: 'nj',
  0x0DA7: 't', 0x0DA8: 'th', 0x0DA9: 'd', 0x0DAA: 'dh', 0x0DAB: 'n', 0x0DAC: 'nd',
  0x0DAD: 'th', 0x0DAE: 'th', 0x0DAF: 'd', 0x0DB0: 'dh', 0x0DB1: 'n', 0x0DB3: 'nd',
  0x0DB4: 'p', 0x0DB5: 'ph', 0x0DB6: 'b', 0x0DB7: 'bh', 0x0DB8: 'm', 0x0DB9: 'mb',
  0x0DBA: 'y', 0x0DBB: 'r', 0x0DBD: 'l', 0x0DC0: 'w', 0x0DC1: 'sh', 0x0DC2: 'sh',
  0x0DC3: 's', 0x0DC4: 'h', 0x0DC5: 'l', 0x0DC6: 'f'
};

const SINHALA_MATRAS = {
  0x0DCF: 'aa', 0x0DD0: 'ae', 0x0DD1: 'aee', 0x0DD2: 'i', 0x0DD3: 'ii',
  0x0DD4: 'u', 0x0DD6: 'uu', 0x0DD8: 'ri', 0x0DD9: 'e', 0x0DDA: 'ee',
  0x0DDB: 'ai', 0x0DDC: 'o', 0x0DDD: 'oo', 0x0DDE: 'au', 0x0DDF: 'lu'
};

const TAMIL_VOWELS = {
  0x0B85: 'a', 0x0B86: 'aa', 0x0B87: 'i', 0x0B88: 'ii', 0x0B89: 'u', 0x0B8A: 'uu',
  0x0B8E: 'e', 0x0B8F: 'ee', 0x0B90: 'ai', 0x0B92: 'o', 0x0B93: 'oo', 0x0B94: 'au'
};

const TAMIL_CONS = {
  0x0B95: 'k', 0x0B99: 'ng', 0x0B9A: 'ch', 0x0B9C: 'j', 0x0B9E: 'ny', 0x0B9F: 't',
  0x0BA3: 'n', 0x0BA4: 'th', 0x0BA8: 'n', 0x0BA9: 'n', 0x0BAA: 'p', 0x0BAE: 'm',
  0x0BAF: 'y', 0x0BB0: 'r', 0x0BB1: 'r', 0x0BB2: 'l', 0x0BB3: 'l', 0x0BB4: 'zh',
  0x0BB5: 'v', 0x0BB6: 'sh', 0x0BB7: 'sh', 0x0BB8: 's', 0x0BB9: 'h'
};

const TAMIL_MATRAS = {
  0x0BBE: 'aa', 0x0BBF: 'i', 0x0BC0: 'ii', 0x0BC1: 'u', 0x0BC2: 'uu',
  0x0BC6: 'e', 0x0BC7: 'ee', 0x0BC8: 'ai', 0x0BCA: 'o', 0x0BCB: 'oo', 0x0BCC: 'au'
};

const HINDI_VOWELS = {
  0x0905: 'a', 0x0906: 'aa', 0x0907: 'i', 0x0908: 'ii', 0x0909: 'u', 0x090A: 'uu',
  0x090B: 'ri', 0x090F: 'e', 0x0910: 'ai', 0x0913: 'o', 0x0914: 'au'
};

const HINDI_CONS = {
  0x0915: 'k', 0x0916: 'kh', 0x0917: 'g', 0x0918: 'gh', 0x0919: 'ng',
  0x091A: 'ch', 0x091B: 'chh', 0x091C: 'j', 0x091D: 'jh', 0x091E: 'ny',
  0x091F: 't', 0x0920: 'th', 0x0921: 'd', 0x0922: 'dh', 0x0923: 'n',
  0x0924: 't', 0x0925: 'th', 0x0926: 'd', 0x0927: 'dh', 0x0928: 'n', 0x0929: 'n',
  0x092A: 'p', 0x092B: 'ph', 0x092C: 'b', 0x092D: 'bh', 0x092E: 'm',
  0x092F: 'y', 0x0930: 'r', 0x0931: 'r', 0x0932: 'l', 0x0933: 'l', 0x0935: 'v',
  0x0936: 'sh', 0x0937: 'sh', 0x0938: 's', 0x0939: 'h',
  0x0958: 'q', 0x0959: 'kh', 0x095A: 'gh', 0x095B: 'z', 0x095C: 'r', 0x095D: 'rh', 0x095E: 'f'
};

const HINDI_MATRAS = {
  0x093E: 'aa', 0x093F: 'i', 0x0940: 'ii', 0x0941: 'u', 0x0942: 'uu',
  0x0943: 'ri', 0x0947: 'e', 0x0948: 'ai', 0x094B: 'o', 0x094C: 'au'
};

function romanizeWord(word) {
  const cps = Array.from(String(word || '')).map(ch => ch.codePointAt(0));
  let out = '';
  for (let i = 0; i < cps.length; i++) {
    const cp = cps[i];
    const next = i + 1 < cps.length ? cps[i + 1] : 0;

    // Sinhala
    if (SINHALA_VOWELS[cp]) {
      out += SINHALA_VOWELS[cp];
      continue;
    }
    if (SINHALA_CONS[cp]) {
      out += SINHALA_CONS[cp];
      if (next === 0x0DCA) {
        i++;
        if (i + 1 < cps.length && cps[i + 1] === 0x200D) i++;
      } else if (SINHALA_MATRAS[next]) {
        out += SINHALA_MATRAS[next];
        i++;
      } else if (next !== 0x200D) {
        out += 'a';
      }
      continue;
    }
    if (cp === 0x0D82 || cp === 0x0D81) { out += 'ng'; continue; }
    if (cp === 0x0D83) { out += 'h'; continue; }

    // Tamil
    if (TAMIL_VOWELS[cp]) {
      out += TAMIL_VOWELS[cp];
      continue;
    }
    if (TAMIL_CONS[cp]) {
      out += TAMIL_CONS[cp];
      if (next === 0x0BCD) {
        i++;
      } else if (TAMIL_MATRAS[next]) {
        out += TAMIL_MATRAS[next];
        i++;
      } else {
        out += 'a';
      }
      continue;
    }
    if (cp === 0x0B82 || cp === 0x0B83) { out += 'h'; continue; }

    // Hindi / Devanagari
    if (HINDI_VOWELS[cp]) {
      out += HINDI_VOWELS[cp];
      continue;
    }
    if (HINDI_CONS[cp]) {
      out += HINDI_CONS[cp];
      let j = i + 1;
      if (j < cps.length && cps[j] === 0x093C) j++;
      const after = j < cps.length ? cps[j] : 0;
      if (after === 0x094D) {
        i = j;
      } else if (HINDI_MATRAS[after]) {
        out += HINDI_MATRAS[after];
        i = j;
      } else {
        const isFinal = j >= cps.length;
        if (!isFinal) out += 'a';
        i = j - 1;
      }
      continue;
    }
    if (cp === 0x0901 || cp === 0x0902) { out += 'n'; continue; }
    if (cp === 0x0903) { out += 'h'; continue; }

    if (cp !== 0x200C && cp !== 0x200D) {
      out += String.fromCodePoint(cp);
    }
  }
  return out;
}

function hasIndicScript(text) {
  return /[\u0D80-\u0DFF\u0B80-\u0BFF\u0900-\u097F]/.test(String(text || ''));
}

function romanizeText(text) {
  const s = String(text || '').trim();
  if (!s || !hasIndicScript(s)) return '';
  return s.split(/\n/).map(line =>
    line.split(/(\s+)/).map(tok => (/^\s+$/.test(tok) ? tok : romanizeWord(tok))).join('')
  ).join('\n').trim();
}

if (typeof module === 'object' && module.exports) {
  module.exports = { romanizeText, romanizeWord, hasIndicScript };
}
if (typeof window !== 'undefined') {
  window.romanizeText = romanizeText;
  window.hasIndicScript = hasIndicScript;
}
