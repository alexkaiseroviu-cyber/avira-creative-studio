import { router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { AviraChampagneGradient, BrandHeader, LaunchIntro, AVIRA_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { ScreenContainer } from "@/components/screen-container";
import { listLocalProjects, type StoredProject } from "@/features/projects/local-repository";

const formatDuration = (durationUs: number) => {
  const seconds = Math.max(0, Math.round(durationUs / 1_000_000));
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
};

const formatSavedAt = (savedAt: string) => {
  const date = new Date(savedAt);
  if (Number.isNaN(date.getTime())) return "Saved locally";
  return date.toLocaleDateString(undefined, { month: "short", day: "numeric" });
};

export default function HomeScreen() {
  const [showLaunch, setShowLaunch] = useState(true);
  const [projects, setProjects] = useState<StoredProject[]>([]);

  useFocusEffect(useCallback(() => {
    let active = true;
    listLocalProjects().then((items) => {
      if (active) setProjects(items);
    }).catch(() => undefined);
    return () => { active = false; };
  }, []));

  const visibleProjects = projects.slice(0, 3);
  return <ScreenContainer style={styles.screen}>
    <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
      <BrandHeader dark onProfile={() => router.push("/(tabs)/profile")} onVectra={() => router.push("/vectra")} />
      <View style={styles.hero}>
        <Text style={styles.eyebrow}>A.V.I.R.A. / CREATIVE STUDIO</Text>
        <Text style={styles.title}>Make something unmistakable.</Text>
        <Text style={styles.subtitle}>A focused studio for images, motion, and worlds you can carry with you.</Text>
      </View>
      <Pressable accessibilityRole="button" accessibilityLabel="Create a new project" style={styles.createCard} onPress={() => router.push("/(tabs)/create")}>
        <AviraChampagneGradient style={styles.createGradient} />
        <View style={styles.createCopy}><Text style={styles.createEyebrow}>START FROM A BLANK FRAME</Text><Text style={styles.createTitle}>Create something new</Text><Text style={styles.createBody}>Photo, video, wallpaper, or canvas.</Text></View>
        <View style={styles.createArrow}><Text style={styles.createArrowText}>↗</Text></View>
      </Pressable>
      <View style={styles.statusRow}><View style={styles.statusDot} /><Text style={styles.statusText}>LOCAL WORKSPACE READY</Text><View style={styles.statusRule} /><Text style={styles.statusDetail}>Works offline</Text></View>
      <View style={styles.sectionHeader}><View><Text style={styles.sectionEyebrow}>YOUR STUDIO</Text><Text style={styles.sectionTitle}>Continue editing</Text></View><Pressable accessibilityRole="button" accessibilityLabel="See all projects" onPress={() => router.push("/(tabs)/projects")}><Text style={styles.link}>See all  →</Text></Pressable></View>
      {visibleProjects.length ? <View style={styles.projectList}>{visibleProjects.map((project, index) => <ProjectCard key={project.document.id} project={project} index={index} />)}</View> : <EmptyProjectCard onPress={() => router.push("/(tabs)/create")} />}
      <View style={styles.sectionHeader}><View><Text style={styles.sectionEyebrow}>TOOLS</Text><Text style={styles.sectionTitle}>Choose your medium</Text></View></View>
      <View style={styles.toolGrid}><ToolCard label="Photo" detail="Edit & grade" icon="✦" onPress={() => router.push("/editor/photo")} /><ToolCard label="Video" detail="Cut & compose" icon="▶" onPress={() => router.push("/(tabs)/create")} /><ToolCard label="Wallpaper" detail="Design a world" icon="◈" onPress={() => router.push("/editor/wallpaper")} /></View>
      <View style={styles.footer}><Text style={styles.footerBrand}>VECTRA TECHNOLOGIES</Text><Text style={styles.footerText}>Private by design · Your work stays yours</Text></View>
    </ScrollView>
    {showLaunch ? <LaunchIntro onFinished={() => setShowLaunch(false)} /> : null}
  </ScreenContainer>;
}

function ProjectCard({ project, index }: { project: StoredProject; index: number }) {
  return <Pressable accessibilityRole="button" accessibilityLabel={`Open ${project.document.title}`} style={styles.projectCard} onPress={() => router.push({ pathname: "/editor/video", params: { projectId: project.document.id } })}>
    <View style={[styles.projectThumb, index === 1 && styles.projectThumbAlt, index === 2 && styles.projectThumbThird]}><AviraMicroMark size={34} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.ivory} /><Text style={styles.thumbIndex}>{String(index + 1).padStart(2, "0")}</Text></View>
    <View style={styles.projectCopy}><Text numberOfLines={1} style={styles.cardLabel}>{project.document.title}</Text><Text style={styles.cardMeta}>Video · {formatDuration(project.document.durationUs)} · {formatSavedAt(project.savedAt)}</Text></View>
    <Text style={styles.cardArrow}>→</Text>
  </Pressable>;
}

function EmptyProjectCard({ onPress }: { onPress: () => void }) {
  return <Pressable accessibilityRole="button" accessibilityLabel="Start your first project" style={styles.emptyCard} onPress={onPress}><View style={styles.emptyMark}><Text style={styles.emptyPlus}>＋</Text></View><View style={styles.projectCopy}><Text style={styles.emptyTitle}>Your next frame starts here.</Text><Text style={styles.emptyBody}>Create a project and it will appear in your studio.</Text></View><Text style={styles.cardArrow}>→</Text></Pressable>;
}

function ToolCard({ label, detail, icon, onPress }: { label: string; detail: string; icon: string; onPress: () => void }) {
  return <Pressable accessibilityRole="button" accessibilityLabel={`Open ${label} tools`} style={styles.toolCard} onPress={onPress}><Text style={styles.toolIcon}>{icon}</Text><Text style={styles.toolLabel}>{label}</Text><Text style={styles.toolDetail}>{detail}</Text></Pressable>;
}

const styles = StyleSheet.create({
  screen: { backgroundColor: AVIRA_COLORS.obsidian },
  content: { padding: 22, paddingBottom: 122, gap: 24 },
  hero: { paddingTop: 50 },
  eyebrow: { color: AVIRA_COLORS.platinum, fontSize: 10, fontWeight: "800", letterSpacing: 2.1 },
  title: { color: AVIRA_COLORS.ivory, fontSize: 40, lineHeight: 42, fontWeight: "800", letterSpacing: -1.8, marginTop: 12, maxWidth: 330 },
  subtitle: { color: AVIRA_COLORS.mutedOnDark, fontSize: 15, lineHeight: 22, marginTop: 15, maxWidth: 335 },
  createCard: { minHeight: 142, borderRadius: 24, overflow: "hidden", padding: 20, flexDirection: "row", alignItems: "flex-end", justifyContent: "space-between", backgroundColor: AVIRA_COLORS.carbonFiber },
  createGradient: { opacity: 0.98 },
  createCopy: { zIndex: 1 },
  createEyebrow: { color: AVIRA_COLORS.obsidian, fontSize: 9, fontWeight: "900", letterSpacing: 1.4 },
  createTitle: { color: AVIRA_COLORS.obsidian, fontSize: 22, fontWeight: "900", marginTop: 9 },
  createBody: { color: "#45382C", fontSize: 12, fontWeight: "700", marginTop: 5 },
  createArrow: { width: 44, height: 44, borderRadius: 22, backgroundColor: "rgba(10,10,11,0.88)", alignItems: "center", justifyContent: "center", zIndex: 1 },
  createArrowText: { color: AVIRA_COLORS.ivory, fontSize: 24, marginTop: -3 },
  statusRow: { flexDirection: "row", alignItems: "center", gap: 7, minHeight: 24 },
  statusDot: { width: 7, height: 7, borderRadius: 4, backgroundColor: AVIRA_COLORS.champagneEnd },
  statusText: { color: AVIRA_COLORS.ivory, fontSize: 9, fontWeight: "900", letterSpacing: 1.1 },
  statusRule: { flex: 1, height: 1, backgroundColor: AVIRA_COLORS.nightBorder, marginHorizontal: 3 },
  statusDetail: { color: AVIRA_COLORS.mutedOnDark, fontSize: 10 },
  sectionHeader: { flexDirection: "row", justifyContent: "space-between", alignItems: "flex-end", marginTop: 8 },
  sectionEyebrow: { color: AVIRA_COLORS.mutedOnDark, fontSize: 9, fontWeight: "800", letterSpacing: 1.7 },
  sectionTitle: { color: AVIRA_COLORS.ivory, fontSize: 21, fontWeight: "800", letterSpacing: -0.4, marginTop: 5 },
  link: { color: AVIRA_COLORS.platinum, fontSize: 11, fontWeight: "800", paddingVertical: 8 },
  projectList: { gap: 9 },
  projectCard: { minHeight: 88, borderRadius: 18, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, flexDirection: "row", alignItems: "center", gap: 12, padding: 10 },
  projectThumb: { width: 66, height: 66, borderRadius: 13, backgroundColor: "#25231F", alignItems: "center", justifyContent: "center", position: "relative" },
  projectThumbAlt: { backgroundColor: "#22262B" },
  projectThumbThird: { backgroundColor: "#1D2225" },
  thumbIndex: { position: "absolute", right: 6, bottom: 5, color: AVIRA_COLORS.platinum, fontSize: 8, fontWeight: "800" },
  projectCopy: { flex: 1, minWidth: 0 },
  cardLabel: { color: AVIRA_COLORS.ivory, fontSize: 14, fontWeight: "800" },
  cardMeta: { color: AVIRA_COLORS.mutedOnDark, fontSize: 10, marginTop: 5 },
  cardArrow: { color: AVIRA_COLORS.platinum, fontSize: 20, paddingHorizontal: 5 },
  emptyCard: { minHeight: 96, borderRadius: 18, borderWidth: 1, borderStyle: "dashed", borderColor: AVIRA_COLORS.nightBorder, flexDirection: "row", alignItems: "center", gap: 12, padding: 14 },
  emptyMark: { width: 66, height: 66, borderRadius: 13, backgroundColor: AVIRA_COLORS.carbonFiber, alignItems: "center", justifyContent: "center" },
  emptyPlus: { color: AVIRA_COLORS.platinum, fontSize: 28 },
  emptyTitle: { color: AVIRA_COLORS.ivory, fontSize: 14, fontWeight: "800" },
  emptyBody: { color: AVIRA_COLORS.mutedOnDark, fontSize: 11, lineHeight: 16, marginTop: 5 },
  toolGrid: { flexDirection: "row", gap: 9 },
  toolCard: { flex: 1, minHeight: 108, borderRadius: 17, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, padding: 13 },
  toolIcon: { color: AVIRA_COLORS.platinum, fontSize: 22, height: 29 },
  toolLabel: { color: AVIRA_COLORS.ivory, fontSize: 13, fontWeight: "800", marginTop: 10 },
  toolDetail: { color: AVIRA_COLORS.mutedOnDark, fontSize: 10, marginTop: 4 },
  footer: { alignItems: "center", gap: 6, marginTop: 8 },
  footerBrand: { color: AVIRA_COLORS.platinum, fontSize: 9, fontWeight: "900", letterSpacing: 2.2 },
  footerText: { color: AVIRA_COLORS.mutedOnDark, fontSize: 10 },
});
