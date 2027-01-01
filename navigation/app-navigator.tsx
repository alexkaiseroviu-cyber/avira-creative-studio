import React, { useCallback, useEffect, useState } from "react";
import { BackHandler, Pressable, StyleSheet, Text, View, useWindowDimensions } from "react-native";
import { IconSymbol } from "@/components/ui/icon-symbol";
import type { IconSymbolName } from "@/components/ui/icon-symbol.types";
import { Fonts } from "@/lib/_core/theme";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useAviraFeedback } from "@/components/avira-feedback";
import { AVIRA_COLORS } from "@/components/avira-brand";
import { createNavigationEntry, AviraNavigationContextProvider, setNavigationActions, type NavigationEntry, type RouteTarget } from "@/lib/navigation/router";

import HomeScreen from "@/app/(tabs)/index";
import ProjectsScreen from "@/app/(tabs)/projects";
import CreateScreen from "@/app/(tabs)/create";
import AssetsScreen from "@/app/(tabs)/assets";
import ProfileScreen from "@/app/(tabs)/profile";
import PhotoEditorScreen from "@/app/editor/photo";
import VideoEditorScreen from "@/app/editor/video";
import WallpaperEditorScreen from "@/app/editor/wallpaper";
import OAuthCallbackScreen from "@/app/oauth/callback";
import FeedbackSettingsScreen from "@/app/settings/feedback";
import VectraLauncherScreen from "@/app/vectra";
import CapabilitiesScreen from "@/app/dev/capabilities";
import ThemeLabScreen from "@/app/dev/theme-lab";

const tabs = [
  { path: "/(tabs)", label: "Home", icon: "house" as const, activeIcon: "house.fill" as const },
  { path: "/(tabs)/projects", label: "Projects", icon: "folder" as const, activeIcon: "folder.fill" as const },
  { path: "/(tabs)/create", label: "Create", icon: "plus.circle.fill" as const, activeIcon: "plus.circle.fill" as const },
  { path: "/(tabs)/assets", label: "Assets", icon: "photo.on.rectangle" as const, activeIcon: "photo.on.rectangle" as const },
  { path: "/(tabs)/profile", label: "Profile", icon: "person.crop.circle" as const, activeIcon: "person.crop.circle" as const },
];
const screens: Record<string, React.ComponentType> = {
  "/(tabs)": HomeScreen,
  "/(tabs)/projects": ProjectsScreen,
  "/(tabs)/create": CreateScreen,
  "/(tabs)/assets": AssetsScreen,
  "/(tabs)/profile": ProfileScreen,
  "/editor/photo": PhotoEditorScreen,
  "/editor/video": VideoEditorScreen,
  "/editor/wallpaper": WallpaperEditorScreen,
  "/oauth/callback": OAuthCallbackScreen,
  "/settings/feedback": FeedbackSettingsScreen,
  "/vectra": VectraLauncherScreen,
  "/dev/capabilities": CapabilitiesScreen,
  "/dev/theme-lab": ThemeLabScreen,
};
const tabPaths = new Set(tabs.map((tab) => tab.path));

function normalizePath(pathname: string) {
  if (pathname === "/" || pathname === "/(tabs)/index") return "/(tabs)";
  return pathname;
}

export default function AppNavigator() {
  const [stack, setStack] = useState<NavigationEntry[]>(() => [createNavigationEntry("/(tabs)")]);
  const current = stack[stack.length - 1];
  const { width, height } = useWindowDimensions();
  const insets = useSafeAreaInsets();
  const feedback = useAviraFeedback();
  const vertical = width >= 760 || (width > height && width >= 620);
  const showTabs = tabPaths.has(current.pathname);

  const push = useCallback((target: RouteTarget) => {
    const entry = createNavigationEntry(target);
    entry.pathname = normalizePath(entry.pathname);
    setStack((previous) => [...previous, entry]);
  }, []);
  const replace = useCallback((target: RouteTarget) => {
    const entry = createNavigationEntry(target);
    entry.pathname = normalizePath(entry.pathname);
    setStack((previous) => [...previous.slice(0, -1), entry]);
  }, []);
  const back = useCallback(() => {
    setStack((previous) => previous.length > 1 ? previous.slice(0, -1) : previous);
  }, []);

  useEffect(() => {
    setNavigationActions({ push, replace, back });
    return () => setNavigationActions(null);
  }, [push, replace, back]);

  useEffect(() => {
    const subscription = BackHandler.addEventListener("hardwareBackPress", () => {
      if (stack.length <= 1) return false;
      back();
      return true;
    });
    return () => subscription.remove();
  }, [back, stack.length]);

  const Screen = screens[current.pathname] ?? HomeScreen;
  const tabBar = showTabs ? (
    <View style={[
      styles.tabBar,
      vertical
        ? [styles.verticalBar, { paddingTop: Math.max(insets.top, 12), paddingBottom: Math.max(insets.bottom, 12) }]
        : { paddingBottom: Math.max(insets.bottom, 8) },
    ]}>
      {tabs.map((tab) => {
        const active = current.pathname === tab.path;
        const isCreate = tab.path === "/(tabs)/create";
        return (
          <Pressable
            key={tab.path}
            accessibilityRole="button"
            accessibilityState={{ selected: active }}
            accessibilityLabel={tab.label}
            onPress={() => {
              feedback.trigger("select");
              const entry = createNavigationEntry(tab.path);
              setStack((previous) => [...previous.slice(0, -1), entry]);
            }}
            style={({ pressed }) => [styles.tabButton, vertical && styles.verticalButton, pressed && styles.tabButtonPressed]}
          >
            <IconSymbol name={(active ? tab.activeIcon : tab.icon) as IconSymbolName} size={isCreate ? 29 : 22} color={active ? AVIRA_COLORS.ivory : AVIRA_COLORS.mutedOnDark} weight={active ? "semibold" : "regular"} />
            <Text style={[styles.tabLabel, { color: active ? AVIRA_COLORS.ivory : AVIRA_COLORS.mutedOnDark }]}>{tab.label}</Text>
          </Pressable>
        );
      })}
    </View>
  ) : null;

  return (
    <AviraNavigationContextProvider current={current} focused>
      <View style={styles.root}>
        <View style={styles.screen}><Screen key={current.key} /></View>
        {tabBar}
      </View>
    </AviraNavigationContextProvider>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, flexDirection: "row", backgroundColor: AVIRA_COLORS.paper },
  screen: { flex: 1, minWidth: 0 },
  tabBar: { flexDirection: "row", alignItems: "center", justifyContent: "space-around", minHeight: 58, paddingTop: 7, backgroundColor: AVIRA_COLORS.carbonFiber, borderTopColor: AVIRA_COLORS.border, borderTopWidth: StyleSheet.hairlineWidth },
  verticalBar: { width: 78, minHeight: "100%", flexDirection: "column", justifyContent: "center", gap: 18, borderTopWidth: 0, borderRightWidth: StyleSheet.hairlineWidth, borderRightColor: AVIRA_COLORS.border },
  tabButton: { minWidth: 54, minHeight: 48, alignItems: "center", justifyContent: "center", gap: 3, paddingHorizontal: 8 },
  tabButtonPressed: { opacity: 0.55 },
  verticalButton: { minHeight: 58, width: "100%" },
  tabLabel: { fontFamily: Fonts.sans, fontSize: 10, fontWeight: "700" },
});
