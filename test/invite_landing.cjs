// Run with node test/invite_landing.cjs. No browser, Firebase or network needed.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const script = fs.readFileSync('web/landing.html', 'utf8').match(/<script>([\s\S]*?)<\/script>/)[1];

function openLanding(query) {
  const elements = new Map();
  function element(id) {
    if (!elements.has(id)) elements.set(id, {
      style: {}, setAttribute() {}, appendChild() {}, addEventListener() {}
    });
    return elements.get(id);
  }
  const document = {
    documentElement: {}, getElementById: element, querySelector: element,
    querySelectorAll: () => Array.from({length: 10}, () => ({})),
    createElement: element
  };
  const navigator = {language: 'en'};
  const window = {navigator, matchMedia: () => ({matches: false}), addEventListener() {}};
  vm.runInNewContext(script, {URLSearchParams, location:{search:query}, navigator, window, document});
  return {element, params:new URL(element('openApp').href,'https://elver-codex.web.app').searchParams};
}

for (const lang of ['en','tr','nl','de']) {
  const strings = JSON.parse(fs.readFileSync('lib/l10n/app_' + lang + '.arb','utf8'));
  for (const visit of ['week','eindhoven']) {
    const {element, params} = openLanding('?visit='+visit+'&ref=invite_'+visit+'&lang='+lang);
    assert.equal(params.get('visit'),visit);
    assert.equal(params.get('ref'),'invite_'+visit);
    assert.equal(element('pitch').textContent,visit==='week'?strings.inviteWeekText:strings.inviteArrivalText);
    assert.equal(element('.qr').hidden,true);
  }
}
assert.equal(openLanding('?visit=week&listing=123').params.get('visit'),null);
assert.equal(openLanding('?visit=other').params.get('visit'),null);
const community = openLanding('?community=abc&code=123&visit=eindhoven').params;
assert.equal(community.get('visit'),null);
assert.equal(community.get('code'),'123');
console.log('Landing copy and routing passed for four languages.');
