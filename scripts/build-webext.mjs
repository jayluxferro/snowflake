#!/usr/bin/env node
/**
 * Pure-Node Safari WebExtension builder for Tor Project's snowflake-webext.
 *
 * Eliminates:
 *   - `npm install` (broken native `wrtc@0.4.7` addon only needed for Node CLI)
 *   - GNU `sed -i` vs BSD `sed -i ''` breakage
 *   - Missing or malformed locale files
 *   - Safari-incompatible CSP (`connect-src` missing `'self'`) and `chrome.management` crashes
 */

import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const ROOT_DIR = path.resolve(__dirname, '..');
const SRC_DIR = path.resolve(process.env.SNOWFLAKE_SRC_DIR || path.join(ROOT_DIR, 'src'));
const OUT_DIR = path.resolve(process.env.SNOWFLAKE_OUT_DIR || path.join(ROOT_DIR, 'SafariApp/Extension/Resources'));

function fail(msg) {
  console.error(`[build-webext] ERROR: ${msg}`);
  process.exit(1);
}

function assertExists(p, label) {
  if (!fs.existsSync(p)) {
    fail(`Missing ${label}: ${p}`);
  }
}

/**
 * Extract a string-array literal from upstream src/make.js so new upstream
 * languages, source files, and assets are picked up automatically.
 */
function extractStringArray(source, varName) {
  const re = new RegExp(`(?:const|var|let)\\s+${varName}\\s*=\\s*\\[([\\s\\S]*?)\\];`);
  const match = source.match(re);
  if (!match) {
    fail(`Could not parse array '${varName}' from upstream make.js`);
  }
  const items = [];
  const itemRe = /['"]([^'"]+)['"]/g;
  let m;
  while ((m = itemRe.exec(match[1])) !== null) {
    items.push(m[1]);
  }
  if (items.length === 0) {
    fail(`Parsed empty array '${varName}' from upstream make.js`);
  }
  return items;
}

function getLanguageDisplayName(locale) {
  const bcp47 = locale.replace(/_/g, '-');
  const base = locale.split('_')[0];
  try {
    const dn = new Intl.DisplayNames([bcp47], { type: 'language' });
    const full = dn.of(bcp47);
    if (full && full !== bcp47) return full;
    const shortName = dn.of(base);
    if (shortName && shortName !== base) return shortName;
  } catch {
    // Fallback below
  }
  try {
    const en = new Intl.DisplayNames(['en'], { type: 'language' });
    return en.of(base) || locale;
  } catch {
    return locale;
  }
}

function buildAvailableLangsScript(validLangs) {
  const entries = validLangs.map((lang) => {
    const label = getLanguageDisplayName(lang).replace(/\\/g, '\\\\').replace(/'/g, "\\'");
    return `  ['${lang}', '${label}'],`;
  });
  return `const availableLangs = new Map([\n${entries.join('\n')}\n]);\n\n`;
}

function copyRecursive(src, dest) {
  const stat = fs.statSync(src);
  if (stat.isDirectory()) {
    fs.mkdirSync(dest, { recursive: true });
    for (const entry of fs.readdirSync(src)) {
      if (entry === '.DS_Store') continue;
      copyRecursive(path.join(src, entry), path.join(dest, entry));
    }
  } else {
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.copyFileSync(src, dest);
  }
}

function replaceMacros(content, definitions) {
  let out = content;
  for (const [key, value] of Object.entries(definitions)) {
    out = out.replace(new RegExp(`\\b${key}\\b`, 'g'), String(value));
  }
  return out;
}

function applySafariPatches(filename, content) {
  let out = content;

  if (filename === 'snowflake.js') {
    // Guard setBadgeBackgroundColor in Safari where older/certain WebKit builds may throw or omit it.
    out = out.replace(
      /chrome\.browserAction\.setBadgeBackgroundColor\(\{\s*color:\s*'#d79eff'\s*\}\);/g,
      `if (chrome.browserAction && typeof chrome.browserAction.setBadgeBackgroundColor === 'function') {
      try { chrome.browserAction.setBadgeBackgroundColor({ color: '#d79eff' }); } catch (_) {}
    }`
    );

    // Guard chrome.tabs.create inside onInstalled when Safari has no active window yet.
    out = out.replace(
      /chrome\.tabs\.create\(\{\s*url\s*\}\);/g,
      `try { chrome.tabs.create({ url }); } catch (e) { console.log('Snowflake: could not open consent tab:', e); }`
    );
  }

  if (filename === 'consent.js') {
    // Guard consentMessages if clicked before fetch resolves, and handle missing chrome.management in Safari.
    out = out.replace(
      /button\.setAttribute\("data-msgid", "__MSG_consented__"\);\s*fill\(button, \(m\) => \{\s*return consentMessages\.getMessage\(m\);\s*\}\);/m,
      `button.setAttribute("data-msgid", "__MSG_consented__");
    if (consentMessages) {
      fill(button, (m) => consentMessages.getMessage(m));
    } else if (chrome.i18n && typeof chrome.i18n.getMessage === "function") {
      button.textContent = chrome.i18n.getMessage("consented") || "Consented";
    }`
    );

    out = out.replace(
      /chrome\.management\.uninstallSelf\(\{\s*showConfirmDialog:\s*true,\s*\}\);/m,
      `if (chrome.management && typeof chrome.management.uninstallSelf === "function") {
      chrome.management.uninstallSelf({ showConfirmDialog: true });
    } else {
      try { port.postMessage({ enabled: false }); } catch (_) {}
      let notice = document.getElementById("safari-uninstall-notice");
      if (!notice) {
        notice = document.createElement("p");
        notice.id = "safari-uninstall-notice";
        notice.className = "alert alert-info mt-3";
        notice.textContent = "To disable or remove Snowflake in Safari, open Safari \\u2192 Settings \\u2192 Extensions and uncheck Snowflake, or move Snowflake.app to the Trash.";
        removeBtn.insertAdjacentElement("afterend", notice);
      }
    }`
    );

    // Wire up the language switcher dropdown (bootstrap.js is not bundled in upstream webext).
    out += `
// Safari UI enhancement: toggle language dropdown without bootstrap.js
document.addEventListener("DOMContentLoaded", function() {
  const toggleBtn = document.getElementById("language-switcher");
  const menu = document.getElementById("supported-languages");
  if (!toggleBtn || !menu) return;
  toggleBtn.addEventListener("click", function(event) {
    event.stopPropagation();
    const isOpen = menu.classList.toggle("show");
    toggleBtn.setAttribute("aria-expanded", String(isOpen));
  });
  document.addEventListener("click", function() {
    menu.classList.remove("show");
    toggleBtn.setAttribute("aria-expanded", "false");
  });
});
`;
  }

  return out;
}

const MAX_SAFARI_DESC_LEN = 112;

function clampSafariDescription(text, maxLen = MAX_SAFARI_DESC_LEN) {
  if (text.length <= maxLen) return text;
  const budget = maxLen - 1; // leave room for ellipsis
  let cut = text.slice(0, budget);
  const lastSpace = cut.lastIndexOf(' ');
  if (lastSpace > Math.floor(budget * 0.6)) {
    cut = cut.slice(0, lastSpace);
  }
  cut = cut.replace(/[,;:\s]+$/u, '');
  return `${cut}…`;
}

function validateLocaleFile(filePath, lang) {
  let parsed;
  try {
    parsed = JSON.parse(fs.readFileSync(filePath, 'utf8'));
  } catch (err) {
    return { ok: false, reason: `invalid JSON (${err.message})` };
  }
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    return { ok: false, reason: 'root is not an object' };
  }
  if (!parsed.appDesc || typeof parsed.appDesc.message !== 'string' || !parsed.appDesc.message.trim()) {
    return { ok: false, reason: 'missing non-empty appDesc.message' };
  }
  for (const [key, val] of Object.entries(parsed)) {
    if (!/^[A-Za-z0-9_@]+$/.test(key)) {
      return { ok: false, reason: `invalid message key '${key}'` };
    }
    if (!val || typeof val !== 'object' || typeof val.message !== 'string') {
      return { ok: false, reason: `key '${key}' missing string message` };
    }
  }
  return { ok: true, count: Object.keys(parsed).length, lang, data: parsed };
}

function main() {
  assertExists(SRC_DIR, 'upstream snowflake-webext directory (run ./scripts/sync-upstream.sh first)');
  const makeJsPath = path.join(SRC_DIR, 'make.js');
  const pkgPath = path.join(SRC_DIR, 'package.json');
  const manifestBasePath = path.join(SRC_DIR, 'webext/manifest_base.json');
  assertExists(makeJsPath, 'upstream make.js');
  assertExists(pkgPath, 'upstream package.json');
  assertExists(manifestBasePath, 'upstream manifest_base.json');

  const makeJs = fs.readFileSync(makeJsPath, 'utf8');
  const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));
  const badgeLangs = extractStringArray(makeJs, 'badgeLangs');
  const coreFiles = extractStringArray(makeJs, 'FILES');
  const sharedFiles = extractStringArray(makeJs, 'SHARED_FILES');

  console.log(`[build-webext] Building Snowflake WebExtension v${pkg.version} for Safari (MV2 persistent background)...`);

  // Clean output directory completely so stale upstream files never linger.
  fs.rmSync(OUT_DIR, { recursive: true, force: true });
  fs.mkdirSync(OUT_DIR, { recursive: true });

  // 1. Copy webext runtime scripts (exclude manifest templates and Chrome-only offscreen.html).
  const webextDir = path.join(SRC_DIR, 'webext');
  const excludedWebextFiles = new Set(['manifest_base.json', 'manifestv3_base.json', 'offscreen.html']);
  for (const entry of fs.readdirSync(webextDir)) {
    if (excludedWebextFiles.has(entry) || entry === '.DS_Store') continue;
    copyRecursive(path.join(webextDir, entry), path.join(OUT_DIR, entry));
  }

  // 2. Copy shared static files (excluding _locales, handled cleanly below).
  const staticDir = path.join(SRC_DIR, 'static');
  for (const item of sharedFiles) {
    if (item === '_locales') continue;
    const srcPath = path.join(staticDir, item);
    assertExists(srcPath, `static asset '${item}'`);
    copyRecursive(srcPath, path.join(OUT_DIR, item));
  }

  // 3. Copy and validate locales (messages.json only; omit unused website.json).
  const outLocalesDir = path.join(OUT_DIR, '_locales');
  fs.mkdirSync(outLocalesDir, { recursive: true });

  const validLangs = [];
  const skippedLangs = [];

  for (const lang of badgeLangs) {
    const candidates = [
      path.join(SRC_DIR, 'translation', lang, 'messages.json'),
      path.join(staticDir, '_locales', lang, 'messages.json'),
    ];
    const sourceFile = candidates.find((p) => fs.existsSync(p));
    if (!sourceFile) {
      skippedLangs.push(`${lang} (missing messages.json)`);
      continue;
    }
    const validation = validateLocaleFile(sourceFile, lang);
    if (!validation.ok) {
      skippedLangs.push(`${lang} (${validation.reason})`);
      continue;
    }
    const destDir = path.join(outLocalesDir, lang);
    fs.mkdirSync(destDir, { recursive: true });
    const localeData = validation.data;
    if (localeData.appDesc.message.length > MAX_SAFARI_DESC_LEN) {
      localeData.appDesc.message = clampSafariDescription(localeData.appDesc.message, MAX_SAFARI_DESC_LEN);
    }
    if (localeData.appDesc.message.length > MAX_SAFARI_DESC_LEN) {
      fail(`Locale '${lang}' appDesc still exceeds ${MAX_SAFARI_DESC_LEN} chars`);
    }
    fs.writeFileSync(
      path.join(destDir, 'messages.json'),
      JSON.stringify(localeData, null, 2) + '\n',
      'utf8'
    );
    validLangs.push(lang);
  }

  if (!validLangs.includes('en_US')) {
    fail('Default locale en_US failed validation or is missing');
  }
  console.log(`[build-webext] Validated ${validLangs.length} locales` +
    (skippedLangs.length ? ` (skipped ${skippedLangs.length}: ${skippedLangs.join(', ')})` : ''));

  // 4. Build Safari MV2 manifest.json with Safari-safe CSP.
  const manifest = JSON.parse(fs.readFileSync(manifestBasePath, 'utf8'));
  manifest.manifest_version = 2;
  manifest.background = {
    scripts: ['snowflake.js'],
    persistent: true,
  };
  // Include 'self' in connect-src so consent.html can fetch('./_locales/<lang>/messages.json') in Safari.
  manifest.content_security_policy =
    "default-src 'self'; connect-src 'self' wss://*.freehaven.net wss://*.torproject.net https://*.torproject.net https://*.torproject.net:* https://*.freehaven.net https://*.freehaven.net:*";
  manifest.permissions = ['storage'];

  fs.writeFileSync(
    path.join(OUT_DIR, 'manifest.json'),
    JSON.stringify(manifest, null, 2) + '\n',
    'utf8'
  );

  // 5. Concatenate core Snowflake JS + init-webext.js into snowflake.js.
  const jsBundleParts = [...coreFiles, 'init-webext.js'].map((relPath) => {
    const fullPath = path.join(SRC_DIR, relPath);
    assertExists(fullPath, `JS source '${relPath}'`);
    return `/* --- ${relPath} --- */\n` + fs.readFileSync(fullPath, 'utf8');
  });
  fs.writeFileSync(path.join(OUT_DIR, 'snowflake.js'), jsBundleParts.join('\n\n') + '\n', 'utf8');

  // 6. Generate index.js with Intl.DisplayNames availableLangs + static/index.js.
  const staticIndexJs = fs.readFileSync(path.join(staticDir, 'index.js'), 'utf8');
  fs.writeFileSync(
    path.join(OUT_DIR, 'index.js'),
    buildAvailableLangsScript(validLangs) + staticIndexJs,
    'utf8'
  );

  // 7. Apply deterministic JS macro substitutions + Safari compatibility patches.
  const definitions = {
    SUPPORTS_WEBEXT_OPTIONAL_BACKGROUND_PERMISSION: false,
    USE_V3_MANIFEST: false,
    USE_V3_INIT: false,
    USE_V3_POPUP_INIT: false,
  };

  const jsTargets = [
    'popup.js',
    'embed.js',
    'maybeChangeBackgroundPermission.js',
    'snowflake.js',
    'consent.js',
  ];

  for (const filename of jsTargets) {
    const filePath = path.join(OUT_DIR, filename);
    assertExists(filePath, `generated JS '${filename}'`);
    let content = fs.readFileSync(filePath, 'utf8');
    content = replaceMacros(content, definitions);
    content = applySafariPatches(filename, content);
    fs.writeFileSync(filePath, content, 'utf8');
  }

  // 7b. Strip broken upstream website-only CSS asset references that do not exist in snowflake-webext.
  const indexCssPath = path.join(OUT_DIR, 'index.css');
  if (fs.existsSync(indexCssPath)) {
    const cleanedIndexCss = fs.readFileSync(indexCssPath, 'utf8')
      .replace(/@font-face\s*\{[^}]*SourceSansPro-Regular\.ttf[^}]*\}\s*/g, '');
    fs.writeFileSync(indexCssPath, cleanedIndexCss, 'utf8');
  }
  const bootstrapCssPath = path.join(OUT_DIR, 'bootstrap.css');
  if (fs.existsSync(bootstrapCssPath)) {
    const cleanedBootstrapCss = fs.readFileSync(bootstrapCssPath, 'utf8')
      .replace(/\s*background-image:\s*url\(["']?\.\/images\/onion-bg\.svg["']?\);/g, '');
    fs.writeFileSync(bootstrapCssPath, cleanedBootstrapCss, 'utf8');
  }

  // 8. Self-verification: syntax-check all JS, verify zero unreplaced macros, verify manifest, HTML, and CSS references.
  const allJsFiles = fs.readdirSync(OUT_DIR).filter((f) => f.endsWith('.js'));
  const macroKeys = Object.keys(definitions);

  for (const jsFile of allJsFiles) {
    const fullPath = path.join(OUT_DIR, jsFile);
    const text = fs.readFileSync(fullPath, 'utf8');
    for (const macro of macroKeys) {
      if (new RegExp(`\\b${macro}\\b`).test(text)) {
        fail(`Unreplaced macro '${macro}' found in ${jsFile}`);
      }
    }
    execFileSync(process.execPath, ['--check', fullPath], { stdio: 'pipe' });
  }

  // Verify all local CSS url(...) references exist on disk.
  const allCssFiles = fs.readdirSync(OUT_DIR).filter((f) => f.endsWith('.css'));
  for (const cssFile of allCssFiles) {
    const cssText = fs.readFileSync(path.join(OUT_DIR, cssFile), 'utf8');
    const cssUrlRe = /url\(\s*["']?([^"')]+)["']?\s*\)/g;
    let m;
    while ((m = cssUrlRe.exec(cssText)) !== null) {
      const ref = m[1].trim();
      if (/^(?:data:|https?:|#)/i.test(ref)) continue;
      const cleanRef = ref.replace(/^\.\//, '').split(/[?#]/)[0];
      assertExists(path.join(OUT_DIR, cleanRef), `${cssFile} url('${ref}')`);
    }
  }

  // Verify manifest references exist on disk.
  const referencedFiles = new Set([
    ...Object.values(manifest.icons || {}),
    ...(manifest.background?.scripts || []),
    ...Object.values(manifest.browser_action?.default_icon || {}),
    manifest.browser_action?.default_popup,
  ].filter(Boolean));

  for (const rel of referencedFiles) {
    assertExists(path.join(OUT_DIR, rel), `manifest-referenced resource '${rel}'`);
  }

  // Verify consent.html and embed.html exist and their local script/style/img refs exist.
  for (const htmlFile of ['embed.html', 'consent.html']) {
    const htmlPath = path.join(OUT_DIR, htmlFile);
    assertExists(htmlPath, htmlFile);
    const html = fs.readFileSync(htmlPath, 'utf8');
    const refRe = /(?:src|href)=["']([^"']+)["']/g;
    let m;
    while ((m = refRe.exec(html)) !== null) {
      const ref = m[1];
      if (/^https?:\/\//i.test(ref) || ref.startsWith('#')) continue;
      const cleanRef = ref.replace(/^\.\//, '');
      assertExists(path.join(OUT_DIR, cleanRef), `${htmlFile} reference '${ref}'`);
    }
  }

  console.log(`[build-webext] SUCCESS: Built & verified Safari WebExtension v${manifest.version} at ${OUT_DIR}`);
}

main();
