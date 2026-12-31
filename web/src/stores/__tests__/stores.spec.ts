import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { useCounterStore } from '../example-store';

vi.mock('#q-app', () => ({
  defineStore: <T>(callback: T) => callback,
}));

describe('src/stores/example-store', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
  });

  it('initializes counter and doubleCount at 0', () => {
    const store = useCounterStore();
    expect(store.counter).toBe(0);
    expect(store.doubleCount).toBe(0);
  });

  it('increments counter and reactively updates doubleCount', () => {
    const store = useCounterStore();
    store.increment();
    store.increment();
    store.increment();
    expect(store.counter).toBe(3);
    expect(store.doubleCount).toBe(6);
  });

  it('handles negative and patched values in doubleCount', () => {
    const store = useCounterStore();
    store.$patch({ counter: -4 });
    expect(store.doubleCount).toBe(-8);
    store.increment();
    expect(store.counter).toBe(-3);
    expect(store.doubleCount).toBe(-6);
  });

  it('isolates state across fresh Pinia instances', () => {
    const storeA = useCounterStore();
    storeA.increment();
    expect(storeA.counter).toBe(1);

    setActivePinia(createPinia());
    const storeB = useCounterStore();
    expect(storeB.counter).toBe(0);
  });
});

describe('src/stores/index', () => {
  it('creates a fresh Pinia instance on each factory invocation', async () => {
    const { default: storeFactory } = await import('../index');
    const piniaA = storeFactory({} as never);
    const piniaB = storeFactory({} as never);

    expect(piniaA).toBeDefined();
    expect(typeof piniaA.install).toBe('function');
    expect(typeof piniaA.use).toBe('function');
    expect(piniaA).not.toBe(piniaB);
  });
});
