// Execute with the actual host application Node binary, including in its deployment image.
import assert from 'node:assert/strict';
const locales = ['en-GB', 'fr-FR', 'de-DE', 'es-ES', 'ar-EG', 'hi-IN', 'ja-JP', 'zh-Hans', 'th-TH'];
assert.ok(process.versions.icu, 'Node ICU support is required');
for (const constructor of [Intl.Collator, Intl.DateTimeFormat, Intl.NumberFormat, Intl.Segmenter]) {
  assert.equal(constructor.supportedLocalesOf(locales).length, locales.length, 'Missing ICU locale data');
}
assert.equal(new Intl.Collator('sv-SE').compare('z', 'å') < 0, true);
assert.equal(new Intl.Collator('de-DE', { sensitivity: 'base' }).compare('e', 'é'), 0);
assert.ok([...new Intl.Segmenter('ja-JP', { granularity: 'word' }).segment('日本語を検索する')].filter(s => s.isWordLike).length > 1);
assert.equal('e\u0301'.normalize('NFC'), 'é');
console.log(JSON.stringify({ node: process.version, icu: process.versions.icu, unicode: process.versions.unicode, cldr: process.versions.cldr, locales, qualification: 'Representative full-ICU behaviour; not exhaustive locale acceptance' }));
