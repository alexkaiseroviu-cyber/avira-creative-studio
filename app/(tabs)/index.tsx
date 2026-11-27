import { router } from "expo-router";
import { useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { BrandHeader, LaunchIntro, AVIRA_COLORS } from "@/components/avira-brand";
import { ScreenContainer } from "@/components/screen-container";

/**
 * Home Screen - NativeWind Example
 *
 * This template uses NativeWind (Tailwind CSS for React Native).
 * You can use familiar Tailwind classes directly in className props.
 *
 * Key patterns:
 * - Use `className` instead of `style` for most styling
 * - Theme colors: use tokens directly (bg-background, text-foreground, bg-primary, etc.); no dark: prefix needed
 * - Responsive: standard Tailwind breakpoints work on web
 * - Custom colors defined in tailwind.config.js
 */
export default function HomeScreen() {
  const [showLaunch, setShowLaunch] = useState(true);
  return <ScreenContainer style={styles.screen}>
    <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
      <BrandHeader onProfile={() => router.push("/(tabs)/profile")} />
      <View style={styles.hero}><Text style={styles.eyebrow}>CREATIVE STUDIO</Text><Text style={styles.title}>Make your next frame unforgettable.</Text><Text style={styles.subtitle}>Photo, video, wallpaper, and AI creation in one focused workspace.</Text></View>
      <Pressable style={styles.createCard} onPress={() => router.push("/(tabs)/create")}><Text style={styles.createTitle}>+ Create something new</Text><Text style={styles.createBody}>Start with a photo, video, wallpaper, or blank canvas.</Text></Pressable>
      <View style={styles.sectionHeader}><Text style={styles.sectionTitle}>Continue editing</Text><Pressable onPress={() => router.push("/(tabs)/projects")}><Text style={styles.link}>See all</Text></Pressable></View>
      <View style={styles.projectRow}><Pressable style={styles.projectCard} onPress={() => router.push("/editor/video")}><View style={[styles.thumb, { backgroundColor: AVIRA_COLORS.obsidian }]}><Text style={styles.thumbMark}>A.V.I.R.A.</Text></View><Text style={styles.cardLabel}>Summer campaign</Text><Text style={styles.cardMeta}>Video · 38 sec</Text></Pressable><Pressable style={styles.projectCard}><View style={[styles.thumb, { backgroundColor: "#D9DEE5" }]}><Text style={[styles.thumbMark, { color: AVIRA_COLORS.obsidian }]}>WALLPAPER</Text></View><Text style={styles.cardLabel}>Midnight wallpaper</Text><Text style={styles.cardMeta}>Wallpaper · Draft</Text></Pressable></View>
    </ScrollView>
    {showLaunch ? <LaunchIntro onFinished={() => setShowLaunch(false)} /> : null}
  </ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { padding: 22, paddingBottom: 110, gap: 25 }, hero: { paddingTop: 62 }, eyebrow: { color: AVIRA_COLORS.muted, fontSize: 11, fontWeight: "800", letterSpacing: 2.2 }, title: { color: AVIRA_COLORS.obsidian, fontSize: 42, lineHeight: 43, fontWeight: "800", letterSpacing: -2.2, marginTop: 10, maxWidth: 310 }, subtitle: { color: AVIRA_COLORS.muted, fontSize: 15, lineHeight: 22, marginTop: 15, maxWidth: 340 }, createCard: { backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 22, padding: 20 }, createTitle: { color: AVIRA_COLORS.surface, fontSize: 19, fontWeight: "800" }, createBody: { color: AVIRA_COLORS.platinum, fontSize: 13, lineHeight: 19, marginTop: 6, maxWidth: 285 }, sectionHeader: { flexDirection: "row", justifyContent: "space-between", alignItems: "center" }, sectionTitle: { color: AVIRA_COLORS.obsidian, fontSize: 19, fontWeight: "800" }, link: { color: AVIRA_COLORS.muted, fontSize: 12, fontWeight: "700" }, projectRow: { flexDirection: "row", gap: 12 }, projectCard: { flex: 1, minWidth: 0 }, thumb: { height: 120, borderRadius: 18, alignItems: "center", justifyContent: "center" }, thumbMark: { color: AVIRA_COLORS.platinum, fontSize: 11, fontWeight: "800", letterSpacing: 2 }, cardLabel: { color: AVIRA_COLORS.obsidian, fontSize: 14, fontWeight: "800", marginTop: 10 }, cardMeta: { color: AVIRA_COLORS.muted, fontSize: 12, marginTop: 4 } });
