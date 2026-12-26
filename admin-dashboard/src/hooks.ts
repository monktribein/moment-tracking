import { useCallback, useEffect, useMemo, useRef, useState, type DependencyList } from "react";

export interface AsyncState<T> {
  data: T | undefined;
  error: Error | null;
  loading: boolean;
  /** Load again; `silent` keeps the current data on screen while it loads. */
  reload: (silent?: boolean) => void;
  setData: (update: T | ((current: T | undefined) => T)) => void;
  /**
   * Shows `change` at once while `work` asks the server for it. When the server agrees the fresh data
   * follows (or `settle` puts the server's answer in, and nothing is loaded again); when it refuses, the
   * old data is back on screen and the error is thrown for the caller to show.
   */
  optimistic: <R>(change: (data: T) => T, work: () => Promise<R>, settle?: (data: T, result: R) => T) => Promise<R>;
}

/** Runs `load` when `deps` change; only the newest call's result is kept. */
export function useAsync<T>(load: () => Promise<T>, deps: DependencyList): AsyncState<T> {
  const [data, setDataState] = useState<T | undefined>(undefined);
  const [error, setError] = useState<Error | null>(null);
  const [loading, setLoading] = useState(true);
  /** Changes on screen that the server has not answered yet. They lie on top of whatever loads meanwhile. */
  const [waiting, setWaiting] = useState<((data: T) => T)[]>([]);
  const ticket = useRef(0);
  const loadRef = useRef(load);
  loadRef.current = load;

  const run = useCallback((silent = false) => {
    const mine = ++ticket.current;
    if (!silent) setLoading(true);
    loadRef
      .current()
      .then((value) => {
        if (mine !== ticket.current) return;
        setDataState(value);
        setError(null);
      })
      .catch((err: unknown) => {
        if (mine !== ticket.current) return;
        setError(err instanceof Error ? err : new Error(String(err)));
      })
      .finally(() => {
        if (mine === ticket.current) setLoading(false);
      });
  }, []);

  useEffect(() => run(), deps); // reruns only when the caller's deps change

  const setData = useCallback((update: T | ((current: T | undefined) => T)) => {
    setDataState((current) =>
      typeof update === "function" ? (update as (c: T | undefined) => T)(current) : update,
    );
  }, []);

  const optimistic = useCallback(
    async <R,>(change: (data: T) => T, work: () => Promise<R>, settle?: (data: T, result: R) => T): Promise<R> => {
      const mine = (current: T) => change(current);
      setWaiting((list) => [...list, mine]);
      try {
        const result = await work();
        setDataState((current) => (current === undefined ? current : settle ? settle(current, result) : change(current)));
        if (!settle) run(true);
        return result;
      } finally {
        setWaiting((list) => list.filter((c) => c !== mine));
      }
    },
    [run],
  );

  const shown = useMemo(() => (data === undefined ? data : waiting.reduce<T>((current, change) => change(current), data)), [data, waiting]);
  return { data: shown, error, loading, reload: run, setData, optimistic };
}

/** For `optimistic`: one row of a list with new values, or without the row (null). */
export const changeRow =
  (id: unknown, patch: object | null) =>
  <List extends { items: { id?: unknown }[] }>(list: List): List => ({ ...list, items: patch ? list.items.map((row) => (row.id === id ? { ...row, ...patch } : row)) : list.items.filter((row) => row.id !== id) });

/** `value`, updated only after it has stopped changing for `ms`. */
export function useDebounced<T>(value: T, ms = 300): T {
  const [debounced, setDebounced] = useState(value);
  useEffect(() => {
    const id = setTimeout(() => setDebounced(value), ms);
    return () => clearTimeout(id);
  }, [value, ms]);
  return debounced;
}

/** Calls `fn` every `ms` while the tab is visible. */
export function useInterval(fn: () => void, ms: number): void {
  const ref = useRef(fn);
  ref.current = fn;
  useEffect(() => {
    const id = setInterval(() => {
      if (!document.hidden) ref.current();
    }, ms);
    return () => clearInterval(id);
  }, [ms]);
}

/**
 * A callback ref and the content width in px of the element it is on (0 until measured).
 * Follows the element when a different one takes the ref.
 */
export function useWidth(): [(el: HTMLElement | null) => void, number] {
  const [el, setEl] = useState<HTMLElement | null>(null);
  const [width, setWidth] = useState(0);
  useEffect(() => {
    if (!el) return;
    const observer = new ResizeObserver(([entry]) => setWidth(Math.floor(entry.contentRect.width)));
    observer.observe(el);
    return () => observer.disconnect();
  }, [el]);
  return [setEl, width];
}
