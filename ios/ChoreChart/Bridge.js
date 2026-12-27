// Runs before index.html's own script. Connects the web page to the iOS app.
// Swift prepends `const SAVED = {…}; const APP_INFO = {…};` and wraps everything
// in a function.

const send = message => window.webkit.messageHandlers.app.postMessage(message);

// index.html shows its app-only controls when this is set.
window.ChoreChartApp = {
  notice: APP_INFO.notice,
  sharingStatus: APP_INFO.sharingStatus,
  exportPdf: name => send({ type: 'export', name }),
  openServerSettings: () => send({ type: 'server' }),
};

// ---------- /api/config is answered by the app ----------
// The month on screen is personal to this device: always open on the current
// month, and never change the one saved in the chart.
const savedMonth = SAVED.month ?? null;
const realFetch = window.fetch;
window.fetch = async (url, options = {}) => {
  if (url !== '/api/config') return realFetch(url, options);
  if (options.method === 'POST') {
    await send({ type: 'save', config: { ...JSON.parse(options.body), month: savedMonth } });
    return new Response(null, { status: 204 });
  }
  return new Response(JSON.stringify({ ...SAVED, month: null }), { status: 200 });
};

// The page keeps its print layout up until this promise settles.
window.print = () => send({ type: 'print' });

// ---------- Touch and phone layout ----------
const dayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
  .map((day, i) => `.calendar-cell:nth-child(7n + ${i + 1}) .calendar-day-number::before { content: "${day} "; }`)
  .join('\n');

const style = document.createElement('style');
style.textContent = `
  :root { -webkit-text-size-adjust: 100%; }
  :root body { -webkit-tap-highlight-color: transparent; }
  @media screen {
    :root .month-nav, :root .icon-button { min-width: 2.75rem; min-height: 2.75rem; }
    :root .drawer label { flex-direction: column; align-items: flex-start; gap: 0.2rem; }
    :root .drawer .helper { font-weight: 400; }
    :root .drawer:not(.is-open) { box-shadow: none; }
    :root main { gap: 1rem; }
    /* Fit all seven days on an upright iPad. */
    :root .calendar-grid { min-width: 0; gap: 0.4rem; }
    :root .calendar-cell { padding: 0.5rem 0.4rem; }
    :root .calendar-cell .badge { padding: 0.25rem 0.5rem; font-size: 0.8rem; min-width: 0; overflow-wrap: anywhere; }
    /* Stays in view when the page scrolls down to today. */
    :root .app-notice { position: sticky; top: 0; z-index: 1; padding: 0.6rem 0.75rem; border-radius: 8px; background: #fff7ed; }
    :root input::-webkit-date-and-time-value { text-align: left; }
    /* iOS date fields otherwise ignore their container's width. */
    :root input[type="date"], :root input[type="month"] {
      -webkit-appearance: none; appearance: none; box-sizing: border-box; min-width: 0; max-width: 100%; height: 2.9rem; background: #fff; text-align: left;
    }
    :root .calendar-cell[aria-current="date"] { border: 2px solid #4f46e5; }
    :root .table-view tbody th { position: sticky; left: 0; }
  }
  @media screen and (max-width: 900px) {
    :root .calendar-cell .badge { padding: 0.2rem 0.4rem; font-size: 0.72rem; }
  }
  /* A seven-column month doesn't fit a phone, so list the days instead. */
  @media screen and (max-width: 719px) {
    :root .calendar-grid { display: flex; flex-direction: column; gap: 0.6rem; }
    :root .calendar-header, :root .calendar-cell.is-outside { display: none; }
    :root .calendar-cell { min-height: 0; padding: 0.75rem; }
    :root .calendar-assignment { flex-direction: row; align-items: baseline; gap: 0.6rem; }
    :root .calendar-cell .badge { padding: 0.25rem 0.6rem; font-size: 0.85rem; }
    :root .calendar-assignment .person { flex: 0 0 5.5rem; overflow-wrap: anywhere; font-size: 0.9rem; }
    :root .month-title { font-size: 1.5rem; }
    ${dayNames}
  }
  @media print {
    :root .top-bar { display: block !important; text-align: center; margin: 0 0 0.5rem; }
    :root .top-bar button, :root .month-nav, :root .chart-content > .helper { display: none; }
    :root main { display: block; transform: none; }
    :root section { width: auto; }
    :root .section-header { margin-bottom: 0.5rem; }
    :root .month-title { font-size: 1.3rem; }
    :root .chart-wrapper { overflow: visible; }
    :root .print-layout-table th, :root .print-layout-table td { padding: 0.25rem 0.4rem; }
  }`;
document.documentElement.appendChild(style);

// Once the chart appears, bring today into view in the phone's day list.
const observer = new MutationObserver(() => {
  if (!document.querySelector('.section-content .calendar-grid')) return;
  observer.disconnect();
  const today = document.querySelector('[aria-current="date"]');
  if (today && window.innerWidth < 720) today.scrollIntoView({ block: 'center' });
});
observer.observe(document, { childList: true, subtree: true });
