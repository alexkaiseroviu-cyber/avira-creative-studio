import { Ionicons } from "@expo/vector-icons";
import { router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { ActivityIndicator, Pressable, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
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
    <View style={styles.content}>
      <Text style={styles.eyebrow}>WORKSPACE</Text>
      <Text style={styles.title}>Projects</Text>
      <Text style={styles.subtitle}>Your editable visual work, ready to continue.</Text>
      {loading ? <View style={styles.status}><ActivityIndicator color={AVIRA_COLORS.obsidian} /><Text style={styles.statusText}>Loading local projects…</Text></View> : projects.length ? <View style={styles.list}>{projects.map((project) => <Pressable key={project.document.id} style={styles.project} onPress={() => router.push({ pathname: "/editor/video", params: { projectId: project.document.id } })}><View style={styles.thumb}><AviraMicroMark size={34} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.platinum} /></View><View style={styles.copy}><Text numberOfLines={1} style={styles.projectTitle}>{project.document.title}</Text><Text style={styles.meta}>Video · {formatDuration(project.document.durationUs)} · {formatSavedAt(project.savedAt)}</Text></View><Ionicons name="chevron-forward" size={20} color={AVIRA_COLORS.muted} /></Pressable>)}</View> : <View style={styles.empty}><Text style={styles.emptyTitle}>Your next frame starts here.</Text><Text style={styles.emptyBody}>Create a project from the Create tab and it will appear in this workspace.</Text><Pressable style={styles.emptyButton} onPress={() => router.push("/create")}><Text style={styles.emptyButtonText}>Create a project</Text><Ionicons name="arrow-forward" size={16} color={AVIRA_COLORS.surface} /></Pressable></View>}
    </View>
  </ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { padding: 22, paddingTop: 30 }, eyebrow: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted }, title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.obsidian, marginTop: 8 }, subtitle: { ...AVIRA_TYPE.bodyLG, color: AVIRA_COLORS.muted, marginTop: 10 }, list: { gap: 12, marginTop: 30 }, project: { minHeight: 96, padding: 14, borderRadius: 20, backgroundColor: AVIRA_COLORS.surface, borderWidth: 1, borderColor: AVIRA_COLORS.border, flexDirection: "row", alignItems: "center", gap: 13 }, thumb: { width: 68, height: 68, borderRadius: 15, backgroundColor: AVIRA_COLORS.obsidian, alignItems: "center", justifyContent: "center" }, copy: { flex: 1 }, projectTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 15 }, meta: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 5 }, empty: { marginTop: 42, padding: 20, borderRadius: 20, borderWidth: 1, borderColor: AVIRA_COLORS.border, borderStyle: "dashed" }, emptyTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian }, emptyBody: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, lineHeight: 20, marginTop: 6 }, emptyButton: { marginTop: 18, borderRadius: 14, backgroundColor: AVIRA_COLORS.obsidian, paddingHorizontal: 14, paddingVertical: 12, flexDirection: "row", alignItems: "center", justifyContent: "space-between" }, emptyButtonText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.surface }, status: { marginTop: 32, alignItems: "center", gap: 10 }, statusText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted } });
