/*
  Scroll-driven app screens (Meng To's scroll-scrubbed-visual-sequence skill):
  scroll position is the only source of truth, normalised to 0..1 per section;
  the picture follows it with light smoothing, so the same position always settles on the same state.

  .tour  a sticky phone; the steps change the screen, and each tall screen scrolls inside the phone
  .reel  a row of phones carried sideways as the page scrolls down

  Plain content instead (html.screens-static, see screens.css) when motion is reduced, or when the
  page cannot scroll itself (an embed that is as tall as the page, where nothing could stay pinned).
*/
(() => {
  const root = document.documentElement;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  root.classList.add('screens-js');

  const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
  const viewport = () => (window.visualViewport ? visualViewport.height : innerHeight);

  // pinning needs a real viewport: an embed sized to the whole page is thousands of pixels tall
  const isStatic = () => reduce.matches || viewport() > 2400;

  const progressOf = (section) => {
    const r = section.getBoundingClientRect();
    const distance = Math.max(1, r.height - viewport());
    return clamp(-r.top / distance);
  };

  // how far a screen image must move to show its foot inside the phone
  const travel = (img) => Math.max(0, img.offsetHeight - img.parentElement.clientHeight);

  function tour(section) {
    const steps = [...section.querySelectorAll('.tour__steps li')];
    const shots = [...section.querySelectorAll('.tour__screen img')];
    const n = shots.length;
    let last = -1;
    return (p) => {
      section.style.setProperty('--p', p.toFixed(4));
      // each step owns an equal share of the scroll; its screen scrolls through that share
      const f = Math.min(n - 1e-6, p * n);
      const i = Math.floor(f);
      const local = clamp((f - i - 0.06) / 0.88);
      shots.forEach((img, k) => {
        const y = k === i ? -travel(img) * local : k < i ? -travel(img) : 0;
        img.style.setProperty('--scroll', `${y.toFixed(1)}px`);
      });
      if (i !== last) {
        shots.forEach((img, k) => {
          img.classList.toggle('is-active', k === i);
          img.classList.toggle('is-past', k < i);
        });
        steps.forEach((li, k) => {
          li.classList.toggle('is-active', k === i);
          li.querySelector('a')?.setAttribute('aria-current', k === i ? 'step' : 'false');
        });
        section.querySelector('.tour__count')?.replaceChildren(`${String(i + 1).padStart(2, '0')} / ${String(n).padStart(2, '0')}`);
        last = i;
      }
    };
  }

  function reel(section) {
    const row = section.querySelector('.reel__row');
    return (p) => {
      const span = Math.max(0, row.scrollWidth - row.clientWidth);
      row.style.setProperty('--x', `${(-span * p).toFixed(1)}px`);
      row.querySelectorAll('.device__screen img').forEach((img) => {
        img.style.setProperty('--scroll', `${(-travel(img) * clamp(p * 1.1)).toFixed(1)}px`);
      });
    };
  }

  const parts = [
    ...[...document.querySelectorAll('.tour')].map((s) => ({ s, draw: tour(s), shown: -1 })),
    ...[...document.querySelectorAll('.reel')].map((s) => ({ s, draw: reel(s), shown: -1 })),
  ];

  let running = false;
  const tick = () => {
    const still = isStatic();
    root.classList.toggle('screens-static', still);
    let moving = false;
    if (!still) {
      parts.forEach((part) => {
        const target = progressOf(part.s);
        // ease toward the scroll position; snap when close, so it settles exactly
        const next = part.shown < 0 ? target : part.shown + (target - part.shown) * 0.22;
        part.shown = Math.abs(target - next) < 0.0004 ? target : next;
        if (part.shown !== target) moving = true;
        part.draw(part.shown);
      });
    }
    running = moving;
    if (moving) requestAnimationFrame(tick);
  };
  const request = () => { if (!running) { running = true; requestAnimationFrame(tick); } };

  // capture catches scrolling on the window and on any element that scrolls the page (an embed's body)
  document.addEventListener('scroll', request, { passive: true, capture: true });
  addEventListener('resize', request);
  window.visualViewport?.addEventListener('resize', request);
  reduce.addEventListener?.('change', request);
  document.querySelectorAll('.device__screen img').forEach((img) => img.complete || img.addEventListener('load', request, { once: true }));
  document.fonts?.ready.then(request);

  // a step link scrolls to that step's place in the section
  document.querySelectorAll('.tour__steps a').forEach((a) => a.addEventListener('click', (e) => {
    if (isStatic()) return;
    const section = a.closest('.tour');
    const links = [...section.querySelectorAll('.tour__steps a')];
    e.preventDefault();
    const k = links.indexOf(a);
    const r = section.getBoundingClientRect();
    const by = r.top + (r.height - viewport()) * ((k + 0.08) / links.length);
    const scroller = document.scrollingElement;
    (scroller.scrollHeight > scroller.clientHeight + 1 ? window : document.body).scrollBy({ top: by, behavior: 'smooth' });
  }));

  request();
})();
