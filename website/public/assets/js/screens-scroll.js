/*
  Scroll-driven app screens (Meng To's scroll-scrubbed-visual-sequence skill):
  native scroll position is the only source of truth, normalised to 0..1 per section,
  one render per animation frame, the same position always gives the same picture.

  .tour  a sticky phone; the steps change the screen, and each tall screen scrolls inside the phone
  .reel  a row of phones carried sideways as the page scrolls down

  Reduced motion: nothing is pinned or moved (screens.css shows plain content).
*/
const reduce = matchMedia('(prefers-reduced-motion: reduce)');
document.documentElement.classList.add('screens-js');

const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const progressOf = (section) => {
  const r = section.getBoundingClientRect();
  const distance = Math.max(1, section.offsetHeight - innerHeight);
  return clamp(-r.top / distance);
};

// how far a screen image must move to show its foot inside the phone
const travel = (img) => {
  const frame = img.parentElement;
  return Math.max(0, img.offsetHeight - frame.clientHeight);
};

function tour(section) {
  const steps = [...section.querySelectorAll('.tour__steps li')];
  const shots = [...section.querySelectorAll('.tour__screen img')];
  const n = shots.length;
  let last = -1;
  return () => {
    const p = progressOf(section);
    section.style.setProperty('--p', p.toFixed(4));
    // each step owns an equal share; a short hold at the start of each share before the screen scrolls
    const f = Math.min(n - 1e-6, p * n);
    const i = Math.floor(f);
    const local = clamp((f - i - 0.18) / 0.72);
    shots.forEach((img, k) => {
      img.classList.toggle('is-active', k === i);
      img.classList.toggle('is-past', k < i);
      const y = k === i ? -travel(img) * local : k < i ? -travel(img) : 0;
      img.style.setProperty('--scroll', `${y.toFixed(1)}px`);
    });
    if (i !== last) {
      steps.forEach((li, k) => {
        li.classList.toggle('is-active', k === i);
        li.querySelector('a')?.setAttribute('aria-current', k === i ? 'step' : 'false');
      });
      last = i;
    }
  };
}

function reel(section) {
  const row = section.querySelector('.reel__row');
  return () => {
    const p = progressOf(section);
    const span = Math.max(0, row.scrollWidth - innerWidth);
    row.style.setProperty('--x', `${(-span * p).toFixed(1)}px`);
    // each phone also scrolls its own screen a little, so the row feels alive
    row.querySelectorAll('.device__screen img').forEach((img) => {
      img.style.setProperty('--scroll', `${(-travel(img) * clamp(p * 1.15)).toFixed(1)}px`);
    });
  };
}

const renders = [
  ...[...document.querySelectorAll('.tour')].map(tour),
  ...[...document.querySelectorAll('.reel')].map(reel),
];
let queued = false;
const frame = () => {
  queued = false;
  if (reduce.matches) return;
  renders.forEach((r) => r());
};
const request = () => { if (!queued) { queued = true; requestAnimationFrame(frame); } };

addEventListener('scroll', request, { passive: true });
addEventListener('resize', request);
reduce.addEventListener?.('change', request);
// image heights decide how far each screen scrolls: measure again as they load
document.querySelectorAll('.device__screen img').forEach((img) => img.complete || img.addEventListener('load', request, { once: true }));
document.fonts?.ready.then(request);

// a step link scrolls to that step's place in the section
document.querySelectorAll('.tour__steps a').forEach((a) => a.addEventListener('click', (e) => {
  const section = a.closest('.tour');
  const steps = [...section.querySelectorAll('.tour__steps a')];
  if (reduce.matches) return;
  e.preventDefault();
  const k = steps.indexOf(a);
  const top = section.getBoundingClientRect().top + scrollY;
  const distance = section.offsetHeight - innerHeight;
  scrollTo({ top: top + distance * ((k + 0.2) / steps.length), behavior: 'smooth' });
}));

request();
