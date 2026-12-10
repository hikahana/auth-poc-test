// Drives a visible Chromium through the dev-up.sh stack. The person only types into Google's
// sign-in page; everything else is done here. Profiles persist so later steps reuse the login.
const { chromium } = require('playwright');
const path = require('path');
const { execFileSync } = require('child_process');

const APP = 'http://localhost:3100';
const KC = 'http://localhost:8180';
const step = process.argv[2];
const WAIT = 15 * 60 * 1000;

async function open(profile) {
  const ctx = await chromium.launchPersistentContext(path.join(__dirname, '.profiles', profile), {
    headless: false,
    ignoreDefaultArgs: ['--enable-automation'],
    args: ['--disable-blink-features=AutomationControlled'],
    viewport: { width: 1000, height: 800 },
  });
  const page = ctx.pages()[0] || (await ctx.newPage());
  const hops = [];
  page.on('framenavigated', (f) => { if (f === page.mainFrame()) hops.push(f.url()); });
  return { ctx, page, hops };
}

const log = (...a) => console.log('[drive]', ...a);
const onKcError = (page) => page.url().startsWith(KC + '/realms/nutfes/');

async function visit(b, url) {
  b.hops.length = 0;
  await b.page.goto(url);
}

async function waitFor(b, pred, what) {
  log('waiting:', what);
  await b.page.waitForFunction(() => true); // settle
  const t0 = Date.now();
  while (Date.now() - t0 < WAIT) {
    if (await pred()) return true;
    await b.page.waitForTimeout(500);
  }
  await b.page.screenshot({ path: path.join(__dirname, '.profiles', 'timeout.png') }).catch(() => {});
  log('last url:', b.page.url());
  throw new Error('timed out: ' + what);
}

async function bodyText(b) {
  try { return await b.page.locator('body').innerText({ timeout: 2000 }); } catch { return ''; }
}

const steps = {
  async staff() {
    const b = await open('staff');
    await visit(b, APP + '/admin/groups/12');
    log('>>> Google の画面で .nutfes アカウントにログインしてください');
    await waitFor(b, async () => b.page.url() === APP + '/admin/groups/12', 'back on /admin/groups/12');
    log('admin: landed on', b.page.url());
    await visit(b, APP + '/user/applications/34');
    await waitFor(b, async () => b.page.url() === APP + '/user/applications/34', 'on /user/applications/34');
    log('user: landed on', b.page.url(), 'hops:', b.hops.length);
    await b.ctx.close();
  },
  async outsider() {
    const b = await open('outsider');
    for (const screen of ['admin', 'user']) {
      await visit(b, `${APP}/${screen}`);
      if (screen === 'admin') log('>>> Google の画面で .nutfes 以外のアカウントにログインしてください');
      await waitFor(b, async () => onKcError(b.page) && !(await b.page.locator('#kc-form-login').count())
        && /(nutfes|実行委員|許可|access|denied|not allowed)/i.test(await bodyText(b)) || b.page.url().startsWith(APP + '/' + screen),
        `${screen}: refused or let in`);
      log(`${screen}: ended on`, b.page.url());
      log(`${screen}: page says:`, (await bodyText(b)).replace(/\s+/g, ' ').slice(0, 200));
    }
    await b.ctx.close();
  },
  // One browser from login to the end: GM2's session cookie does not outlive the browser.
  async disabled() {
    const b = await open('staff');
    for (const screen of ['admin', 'user']) {
      await visit(b, `${APP}/${screen}`);
      await waitFor(b, async () => b.page.url() === `${APP}/${screen}`, `logged in on /${screen}`);
    }
    log('disabling the account (real_google_check.py disable)');
    execFileSync('python3', ['-I', path.join(__dirname, '..', 'real_google_check.py'), 'disable'], { stdio: 'inherit' });
    await visit(b, APP + '/admin');
    await b.page.waitForTimeout(2000);
    log('admin reload ended on', b.page.url());
    await visit(b, APP + '/user');
    await b.page.waitForTimeout(1000);
    log('user before refresh:', b.page.url());
    const btn = b.page.getByRole('button', { name: /期限切れ|expire/i });
    if (await btn.count()) { await btn.first().click(); await b.page.waitForLoadState(); }
    await visit(b, APP + '/user');
    await b.page.waitForTimeout(2000);
    log('user after refresh ended on', b.page.url());
    await visit(b, APP + '/admin');
    await b.page.waitForTimeout(3000);
    log('admin login attempt ended on', b.page.url(), 'says:', (await bodyText(b)).replace(/\s+/g, ' ').slice(0, 200));
    await b.ctx.close();
  },
  async logout() {
    const b = await open('staff');
    await visit(b, APP + '/admin');
    log('>>> 必要なら Google でもう一度 .nutfes アカウントを選んでください');
    await waitFor(b, async () => b.page.url() === APP + '/admin', 'logged in on /admin');
    await b.page.getByRole('button', { name: /ログアウト|log ?out/i }).first().click();
    await waitFor(b, async () => b.page.url().startsWith(APP + '/auth/admin/logged_out'), 'logged out');
    log('logout ended on', b.page.url());
    await visit(b, APP + '/user');
    await b.page.waitForTimeout(2000);
    log('user screen after logout:', b.page.url());
    await b.ctx.close();
  },
};

steps[step]().catch((e) => { console.error('[drive] ERROR', e.message); process.exit(1); });
