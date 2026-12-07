import { Ionicons } from "@expo/vector-icons";
import { Tabs } from "expo-router";
import { Platform, StyleSheet, useWindowDimensions } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { HapticTab } from "@/components/haptic-tab";
import { AVIRA_COLORS } from "@/components/avira-brand";

const icons: Record<string, keyof typeof Ionicons.glyphMap> = { index: "home-outline", projects: "folder-outline", create: "add-circle", assets: "images-outline", profile: "person-outline" };

export default function TabLayout() {
  const insets = useSafeAreaInsets();
  const { width, height } = useWindowDimensions();
  const verticalNavigation = width >= 760 || (width > height && width >= 620);
  const bottom = Platform.OS === "web" ? 10 : Math.max(insets.bottom, 8);

  return (
    <Tabs
      screenOptions={({ route }) => ({
        headerShown: false,
        tabBarActiveTintColor: AVIRA_COLORS.obsidian,
        tabBarInactiveTintColor: AVIRA_COLORS.muted,
        tabBarButton: HapticTab,
        tabBarLabelStyle: styles.label,
        tabBarPosition: verticalNavigation ? "left" : "bottom",
        tabBarStyle: [
          styles.bar,
          verticalNavigation
            ? styles.verticalBar
            : { height: 58 + bottom, paddingBottom: bottom },
        ],
        tabBarIcon: ({ color, size }) => <Ionicons name={icons[route.name] ?? "ellipse-outline"} color={color as string} size={size} />,
      })}
    >
      <Tabs.Screen name="index" options={{ title: "Home" }} />
      <Tabs.Screen name="projects" options={{ title: "Projects" }} />
      <Tabs.Screen name="create" options={{ title: "Create", tabBarIcon: ({ color }) => <Ionicons name="add-circle" color={color as string} size={31} /> }} />
      <Tabs.Screen name="assets" options={{ title: "Assets" }} />
      <Tabs.Screen name="profile" options={{ title: "Profile" }} />
    </Tabs>
  );
}

const styles = StyleSheet.create({
  bar: { borderTopColor: AVIRA_COLORS.border, borderTopWidth: StyleSheet.hairlineWidth, backgroundColor: AVIRA_COLORS.surface, paddingTop: 7 },
  verticalBar: { width: 78, borderTopWidth: 0, borderRightWidth: StyleSheet.hairlineWidth, borderRightColor: AVIRA_COLORS.border, paddingTop: 12, paddingBottom: 12 },
  label: { fontSize: 10, fontWeight: "700" },
});
