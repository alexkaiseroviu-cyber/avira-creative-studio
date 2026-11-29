import { router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { BrandHeader, LaunchIntro, AVIRA_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { ScreenContainer } from "@/components/screen-container";
import { listLocalProjects, type StoredProject } from "@/features/projects/local-repository";

const formatDuration = (durationUs: number) => {
  const seconds = Math.max(0, Math.round(durationUs / 1_000_000));
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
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

  const visibleProjects = projects.slice(0, 2);
  return <ScreenContainer style={styles.screen}>
    <ScrollView contentContainerStyle={styles.content} showsVerticalScrollIndicator={false}>
      <BrandHeader onProfile={() => router.push("/(tabs)/profile")} onVectra={() => router.push("/vectra")} />
      <View style={styles.hero}><Text style={styles.eyebrow}>CREATIVE STUDIO</Text><Text style={styles.title}>Make your next frame unforgettable.</Text><Text style={styles.subtitle}>Photo, video, wallpaper, and AI creation in one focused workspace.</Text></View>
      <Pressable style={styles.createCard} onPress={() => router.push("/(tabs)/create")}><Text style={styles.createTitle}>+ Create something new</Text><Text style={styles.createBody}>Start with a photo, video, wallpaper, or blank canvas.</Text></Pressable>
      <View style={styles.sectionHeader}><Text style={styles.sectionTitle}>Continue editing</Text><Pressable onPress={() => router.push("/(tabs)/projects")}><Text style={styles.link}>See all</Text></Pressable></View>
      {visibleProjects.length ? <View style={styles.projectRow}>{visibleProjects.map((project) => <Pressable key={project.document.id} style={styles.projectCard} onPress={() => router.push({ pathname: "/editor/video", params: { projectId: project.document.id } })}><View style={styles.thumb}><AviraMicroMark size={42} color={AVIRA_COLORS.platinum} pupil={AVIRA_COLORS.platinum} /></View><Text numberOfLines={1} style={styles.cardLabel}>{project.document.title}</Text><Text style={styles.cardMeta}>Video · {formatDuration(project.document.durationUs)}</Text></Pressable>)}</View> : <View style={styles.projectRow}><Pressable style={styles.projectCard} onPress={() => router.push("/editor/video")}><View style={[styles.thumb, { backgroundColor: AVIRA_COLORS.obsidian }]}><Text style={styles.thumbMark}>A.V.I.R.A.</Text></View><Text style={styles.cardLabel}>A.V.I.R.A. Intro</Text><Text style={styles.cardMeta}>Sample video · 0:12</Text></Pressable><Pressable style={styles.projectCard} onPress={() => router.push("/(tabs)/create")}><View style={[styles.thumb, { backgroundColor: AVIRA_COLORS.arctic }]}><Text style={[styles.thumbMark, { color: AVIRA_COLORS.obsidian }]}>START</Text></View><Text style={styles.cardLabel}>Your next project</Text><Text style={styles.cardMeta}>Create something new</Text></Pressable></View>}
    </ScrollView>
    {showLaunch ? <LaunchIntro onFinished={() => setShowLaunch(false)} /> : null}
  </ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { padding: 22, paddingBottom: 110, gap: 25 }, hero: { paddingTop: 62 }, eyebrow: { color: AVIRA_COLORS.muted, fontSize: 11, fontWeight: "800", letterSpacing: 2.2 }, title: { color: AVIRA_COLORS.obsidian, fontSize: 42, lineHeight: 43, fontWeight: "800", letterSpacing: -2.2, marginTop: 10, maxWidth: 310 }, subtitle: { color: AVIRA_COLORS.muted, fontSize: 15, lineHeight: 22, marginTop: 15, maxWidth: 340 }, createCard: { backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 22, padding: 20 }, createTitle: { color: AVIRA_COLORS.surface, fontSize: 19, fontWeight: "800" }, createBody: { color: AVIRA_COLORS.platinum, fontSize: 13, lineHeight: 19, marginTop: 6, maxWidth: 285 }, sectionHeader: { flexDirection: "row", justifyContent: "space-between", alignItems: "center" }, sectionTitle: { color: AVIRA_COLORS.obsidian, fontSize: 19, fontWeight: "800" }, link: { color: AVIRA_COLORS.muted, fontSize: 12, fontWeight: "700" }, projectRow: { flexDirection: "row", gap: 12 }, projectCard: { flex: 1, minWidth: 0 }, thumb: { height: 120, borderRadius: 18, backgroundColor: AVIRA_COLORS.obsidian, alignItems: "center", justifyContent: "center" }, thumbMark: { color: AVIRA_COLORS.platinum, fontSize: 11, fontWeight: "800", letterSpacing: 2 }, cardLabel: { color: AVIRA_COLORS.obsidian, fontSize: 14, fontWeight: "800", marginTop: 10 }, cardMeta: { color: AVIRA_COLORS.muted, fontSize: 12, marginTop: 4 } });
