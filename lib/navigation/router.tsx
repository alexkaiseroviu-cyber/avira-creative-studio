import React, { createContext, useCallback, useContext, useEffect, useMemo } from "react";

export type RouteParams = Record<string, string | string[] | undefined>;
export type RouteTarget = string | { pathname: string; params?: RouteParams };
export type NavigationEntry = { key: number; pathname: string; params: RouteParams };
type NavigationActions = {
  push: (target: RouteTarget) => void;
  replace: (target: RouteTarget) => void;
  back: () => void;
};
type NavigationContextValue = {
  current: NavigationEntry;
  focused: boolean;
  push: NavigationActions["push"];
  replace: NavigationActions["replace"];
  back: NavigationActions["back"];
};
const NavigationContext = createContext<NavigationContextValue | null>(null);
let actions: NavigationActions | null = null;
let nextKey = 1;

function resolveTarget(target: RouteTarget): Omit<NavigationEntry, "key"> {
  const rawPath = typeof target === "string" ? target : target.pathname;
  const params = typeof target === "string" ? {} : target.params ?? {};
  const pathname = rawPath.replace(/\\/+$/, "") || "/";
  return { pathname, params };
}

export function setNavigationActions(value: NavigationActions | null) {
  actions = value;
}

export const router = {
  push(target: RouteTarget) { actions?.push(target); },
  replace(target: RouteTarget) { actions?.replace(target); },
  back() { actions?.back(); },
};

export function useRouter() {
  return router;
}

export function useLocalSearchParams<T extends RouteParams = RouteParams>() {
  const context = useContext(NavigationContext);
  if (!context) throw new Error("useLocalSearchParams must be used inside AviraNavigationProvider");
  return context.current.params as T;
}

export function useFocusEffect(effect: () => void | (() => void)) {
  const context = useContext(NavigationContext);
  if (!context) throw new Error("useFocusEffect must be used inside AviraNavigationProvider");
  useEffect(() => {
    if (!context.focused) return;
    return effect();
  }, [context.focused, effect]);
}

export function useNavigationEntry() {
  const context = useContext(NavigationContext);
  if (!context) throw new Error("Navigation hooks must be used inside AviraNavigationProvider");
  return context;
}

export function createNavigationEntry(target: RouteTarget): NavigationEntry {
  return { ...resolveTarget(target), key: nextKey++ };
}

export function AviraNavigationContextProvider({
  current,
  focused,
  children,
}: {
  current: NavigationEntry;
  focused: boolean;
  children: React.ReactNode;
}) {
  const value = useMemo<NavigationContextValue>(() => ({
    current,
    focused,
    push: (target) => actions?.push(target),
    replace: (target) => actions?.replace(target),
    back: () => actions?.back(),
  }), [current, focused]);
  return <NavigationContext.Provider value={value}>{children}</NavigationContext.Provider>;
}
