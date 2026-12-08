import { Ionicons } from "@expo/vector-icons";
import { router, useFocusEffect } from "@/lib/navigation/router";
import { useCallback, useState } from "react";
import { ActivityIndicator, Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS, AviraMicroMark, BrandHeader } from "@/components/avira-brand";
import { ScreenContainer } from "@/components/screen-container";
import { listLocalProjects, type StoredProject } from "@/features/projects/local-repository";

const formatDuration = (durationUs: number) => {
  const seconds = Math.max(0, Math.round(durationUs / 1_000_000));
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
};

const formatSavedAt = (savedAt: string) => {
  const date = new Date(savedAt);
  if (Number.isNaN(date.getTime())) return "Saved locally";
  return `Updated ${date.toLocaleDateString(undefined, { month: "short", day: "numeric" })}`;
};

export default function ProjectsScreen() {
  const [projects, setProjects] = useState<StoredProject[]>([]);
  const [loading, setLoading] = useState(true);

  useFocusEffect(useCallback(() => {
    let active = true;
    setLoading(true);
    listLocalProjects().then((items) => {
      if (active) {
        setProjects(items);
        setLoading(false);
      }
    }).catch(() => {
      if (active) setLoading(false);
    });
    return () => { active = false; };
  }, []));

  return <ScreenContainer style={styles.screen}>
    <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
      <BrandHeader dark onProfile={() => router.push("/(tabs)/profile")} onVectra={() => router.push("/vectra")} />
      <View style={styles.headerBlock}><Text style={styles.eyebrow}>WORKSPACE / LOCAL ARCHIVE</Text><Text style={styles.title}>Projects</Text><Text style={styles.subtitle}>Every idea, saved close to the canvas and ready when you are.</Text></View>
      <View style={styles.archiveBar}><View><Text style={styles.archiveLabel}>LOCAL PROJECTS</Text><Text style={styles.archiveCount}>{projects.length}</Text></View><View style={styles.archiveStatus}><View style={styles.statusDot} /><Text style={styles.archiveStatusText}>AVAILABLE OFFLINE</Text></View></View>
      {loading ? <View style={styles.status}><ActivityIndicator color={AVIRA_COLORS.platinum} /><Text style={styles.statusText}>Reading local archive…</Text></View> : projects.length ? <View style={styles.list}>{projects.map((project, index) => <ProjectRow key={project.document.id} project={project} index={index} />)}</View> : <View style={styles.empty}><View style={styles.emptyIcon}><AviraMicroMark size={34} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.ivory} /></View><Text style={styles.emptyTitle}>Your archive is waiting.</Text><Text style={styles.emptyBody}>Create a photo, video, or wallpaper project and it will stay available here offline.</Text><Pressable accessibilityRole="button" accessibilityLabel="Create a project" style={styles.emptyButton} onPress={() => router.push("/(tabs)/create")}><Text style={styles.emptyButtonText}>Create a project</Text><Ionicons name="arrow-forward" size={16} color={AVIRA_COLORS.obsidian} /></Pressable></View>}
    </ScrollView>
  </ScreenContainer>;
}

function ProjectRow({ project, index }: { project: StoredProject; index: number }) {
  return <Pressable accessibilityRole="button" accessibilityLabel={`Open ${project.document.title}`} style={styles.project} onPress={() => router.push({ pathname: "/editor/video", params: { projectId: project.document.id } })}><View style={[styles.thumb, index % 3 === 1 && styles.thumbAlt, index % 3 === 2 && styles.thumbThird]}><AviraMicroMark size={34} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.ivory} /><Text style={styles.thumbIndex}>{String(index + 1).padStart(2, "0")}</Text></View><View style={styles.copy}><Text numberOfLines={1} style={styles.projectTitle}>{project.document.title}</Text><Text style={styles.meta}>VIDEO · {formatDuration(project.document.durationUs)}</Text><Text style={styles.saved}>{formatSavedAt(project.savedAt)}</Text></View><Ionicons name="chevron-forward" size={19} color={AVIRA_COLORS.platinum} /></Pressable>;
}

const styles = StyleSheet.create({
  screen: { backgroundColor: AVIRA_COLORS.obsidian },
  content: { padding: 22, paddingBottom: 122 },
  headerBlock: { paddingTop: 50 },
  eyebrow: { color: AVIRA_COLORS.platinum, fontSize: 10, fontWeight: "800", letterSpacing: 1.8 },
  title: { color: AVIRA_COLORS.ivory, fontSize: 40, lineHeight: 42, fontWeight: "800", letterSpacing: -1.8, marginTop: 11 },
  subtitle: { color: AVIRA_COLORS.mutedOnDark, fontSize: 15, lineHeight: 22, marginTop: 13, maxWidth: 335 },
  archiveBar: { marginTop: 29, padding: 16, borderRadius: 18, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, backgroundColor: AVIRA_COLORS.carbonFiber, flexDirection: "row", justifyContent: "space-between", alignItems: "center" },
  archiveLabel: { color: AVIRA_COLORS.mutedOnDark, fontSize: 9, fontWeight: "800", letterSpacing: 1.5 },
  archiveCount: { color: AVIRA_COLORS.ivory, fontSize: 25, fontWeight: "800", marginTop: 4 },
  archiveStatus: { flexDirection: "row", alignItems: "center", gap: 7, borderRadius: 999, backgroundColor: AVIRA_COLORS.obsidian, paddingHorizontal: 10, paddingVertical: 8 },
  statusDot: { width: 7, height: 7, borderRadius: 4, backgroundColor: AVIRA_COLORS.accentEnd },
  archiveStatusText: { color: AVIRA_COLORS.platinum, fontSize: 9, fontWeight: "800", letterSpacing: 0.8 },
  list: { gap: 10, marginTop: 18 },
  project: { minHeight: 96, padding: 12, borderRadius: 19, backgroundColor: AVIRA_COLORS.carbonFiber, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, flexDirection: "row", alignItems: "center", gap: 13 },
  thumb: { width: 70, height: 70, borderRadius: 15, backgroundColor: "#24444B", alignItems: "center", justifyContent: "center", position: "relative" },
  thumbAlt: { backgroundColor: "#243D4A" },
  thumbThird: { backgroundColor: "#203540" },
  thumbIndex: { position: "absolute", right: 6, bottom: 5, color: AVIRA_COLORS.platinum, fontSize: 8, fontWeight: "800" },
  copy: { flex: 1, minWidth: 0 },
  projectTitle: { color: AVIRA_COLORS.ivory, fontSize: 15, fontWeight: "800" },
  meta: { color: AVIRA_COLORS.platinum, fontSize: 9, fontWeight: "800", letterSpacing: 1, marginTop: 7 },
  saved: { color: AVIRA_COLORS.mutedOnDark, fontSize: 10, marginTop: 4 },
  empty: { marginTop: 28, padding: 22, borderRadius: 21, borderWidth: 1, borderColor: AVIRA_COLORS.nightBorder, borderStyle: "dashed", alignItems: "center" },
  emptyIcon: { width: 70, height: 70, borderRadius: 20, backgroundColor: AVIRA_COLORS.carbonFiber, alignItems: "center", justifyContent: "center" },
  emptyTitle: { color: AVIRA_COLORS.ivory, fontSize: 18, fontWeight: "800", marginTop: 17 },
  emptyBody: { color: AVIRA_COLORS.mutedOnDark, fontSize: 12, lineHeight: 19, textAlign: "center", marginTop: 8, maxWidth: 280 },
  emptyButton: { minHeight: 46, marginTop: 19, borderRadius: 14, backgroundColor: AVIRA_COLORS.ivory, paddingHorizontal: 16, paddingVertical: 13, flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 24 },
  emptyButtonText: { color: AVIRA_COLORS.obsidian, fontSize: 12, fontWeight: "900", letterSpacing: 0.3 },
  status: { marginTop: 44, alignItems: "center", gap: 10 },
  statusText: { color: AVIRA_COLORS.mutedOnDark, fontSize: 12 },
});
