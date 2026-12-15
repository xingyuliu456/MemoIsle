import { describe, expect, it, afterEach, vi } from 'vitest';
import { DrawerTapGuard } from '../../entry/src/main/ets/common/DrawerTapGuard.ets';
import { DisplayPrefs } from '../../entry/src/main/ets/common/DisplayPrefs.ets';
import { isHorizontalScroller } from '../src/swipe';

describe('drawer gesture routing', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('suppresses the synthetic tap after dragging, but permits an immediate new tap', () => {
    vi.stubGlobal('TouchType', { Down: 0, Move: 1, Up: 2, Cancel: 3 });
    const guard = new DrawerTapGuard();
    const touch = (type, x) => guard.track({ type, touches: [{ windowX: x, windowY: 0 }] });
    for (const x of [30, 170]) {
      touch(0, 100);
      touch(1, x);
      touch(2, 100);
      expect(guard.allow()).toBe(false);
      touch(0, 100);
      touch(2, 102);
      expect(guard.allow()).toBe(true);
    }
    touch(3, 102);
    expect(guard.allow()).toBe(false);
  });

  it('protects only overflowing horizontal scroll containers including nested labels', () => {
    class Element {
      matches() { return false; }
    }
    vi.stubGlobal('Element', Element);
    vi.stubGlobal('document', {});
    vi.stubGlobal('getComputedStyle', el => el);
    const container = Object.assign(new Element(), { clientWidth: 200, scrollWidth: 400, overflowX: 'auto' });
    const label = Object.assign(new Element(), { parentElement: container });
    expect(isHorizontalScroller(label)).toBe(true);
    container.overflowX = 'visible';
    expect(isHorizontalScroller(label)).toBe(false);
    container.overflowX = 'scroll';
    container.scrollWidth = 200;
    expect(isHorizontalScroller(label)).toBe(false);
  });
});

it('keeps existing defaults on upgrade and validates saved typography', () => {
  const defaults = new DisplayPrefs();
  expect(defaults.editFirst).toBe(false);
  expect(defaults.live).toBe(true);
  expect(new DisplayPrefs({}).live).toBe(true);
  expect(new DisplayPrefs({ live: false }).live).toBe(false);
  expect(new DisplayPrefs({ bodySize: -1, uiSize: 500, uiFont: 45, accent: 100 })).toEqual(defaults);
  const saved = { ...defaults, bodySize: 20, uiSize: 15, editFirst: true, live: true, accent: 3 };
  expect(new DisplayPrefs(saved)).toEqual(saved);
});

it('resets only appearance and leaves both editing choices alone', () => {
  const original = new DisplayPrefs({ editFirst: true, live: false, accent: 3,
    uiFont: 'serif', bodyFont: 'monospace', uiSize: 15, bodySize: 20 });
  expect(DisplayPrefs.resetAppearance(original)).toEqual({ ...new DisplayPrefs(), editFirst: true, live: false });
  expect(original.bodySize).toBe(20);
});
