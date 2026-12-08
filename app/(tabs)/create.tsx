import { Ionicons } from "@expo/vector-icons";
import { router, usePathname } from "expo-router";
import { useState } from "react";
import { Pressable, StyleSheet, Text, TextInput, View } from "react-native";
import { AVIRA_COLORS, AviraRouteMark } from "@/components/avira-brand";
import { AviraMotionIcon } from "@/components/avira-icons";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";
import { saveLocalProject } from "@/features/projects/local-repository";
import { createVideoProject } from "@/features/timeline/project-factory";
import type { ProjectSettings } from "@/features/timeline/model";

const options = [
  { title: "Video Edit", detail: "Multi-track timeline and keyframes", icon: "timeline" as const },
  { title: "Photo Edit", detail: "Adjust, crop, retouch, and enhance", icon: "crop" as const },
  { title: "Wallpaper", detail: "Design for lock and home screens", icon: "ai" as const },
  { title: "Blank Canvas", detail: "Start with your own dimensions", icon: "ai" as const },
];

const canvases: { label: string; canvas: ProjectSettings["canvas"] }[] = [
  { label: "9:16 Story", canvas: { width: 1080, height: 1920 } },
  { label: "16:9 Wide", canvas: { width: 1920, height: 1080 } },
  { label: "1:1 Square", canvas: { width: 1080, height: 1080 } },
];
const frameRates: ProjectSettings["frameRate"][] = [24, 30, 60];

export default function CreateScreen() {
  const pathname = usePathname();
  const feedback = useAviraFeedback();
  const [creating, setCreating] = useState(false);
  const [saving, setSaving] = useState(false);
  const [title, setTitle] = useState("Untitled video");
  const [duration, setDuration] = useState("12");
  const [canvas, setCanvas] = useState(canvases[0].canvas);
  const [frameRate, setFrameRate] = useState<ProjectSettings["frameRate"]>(30);

  const openOption = (title: string) => {
    feedback.trigger("tap");
    if (title === "Video Edit") setCreating(true);
    if (title === "Photo Edit") router.push("/editor/photo");
    if (title === "Wallpaper") router.push("/editor/wallpaper");
  };

  const createProject = async () => {
    if (saving) return;
    setSaving(true);
    setCreating(true);
    feedback.trigger("commit");
    const document = createVideoProject({ title, canvas, frameRate, durationSeconds: Number(duration) || 12 });
    await saveLocalProject(document);
    router.push({ pathname: "/editor/video", params: { projectId: document.id } });
    setSaving(false);
  };

  return <ScreenContainer style={styles.screen}><View style={styles.content}><View style={styles.header}><AviraRouteMark pathname={pathname} size={40} /><Text style={styles.eyebrow}>NEW CREATION</Text><Text style={styles.title}>{creating ? "Shape your project." : "Choose your canvas."}</Text><Text style={styles.subtitle}>{creating ? "Set the foundation. You can refine everything inside the editor." : "A focused starting point for every kind of visual work."}</Text></View>{creating ? <View style={styles.form}><Text style={styles.fieldLabel}>PROJECT TITLE</Text><TextInput value={title} onChangeText={setTitle} style={styles.input} placeholder="Untitled video" placeholderTextColor={AVIRA_COLORS.muted} /><Text style={styles.fieldLabel}>CANVAS</Text><View style={styles.chipRow}>{canvases.map((item) => <Pressable key={item.label} style={[styles.chip, item.canvas.width === canvas.width && item.canvas.height === canvas.height && styles.chipSelected]} onPress={() => setCanvas(item.canvas)}><Text style={[styles.chipText, item.canvas.width === canvas.width && item.canvas.height === canvas.height && styles.chipTextSelected]}>{item.label}</Text></Pressable>)}</View><Text style={styles.fieldLabel}>FRAME RATE</Text><View style={styles.chipRow}>{frameRates.map((rate) => <Pressable key={rate} style={[styles.chip, frameRate === rate && styles.chipSelected]} onPress={() => setFrameRate(rate)}><Text style={[styles.chipText, frameRate === rate && styles.chipTextSelected]}>{rate} fps</Text></Pressable>)}</View><Text style={styles.fieldLabel}>DURATION · SECONDS</Text><TextInput value={duration} onChangeText={setDuration} keyboardType="number-pad" style={styles.input} /><Pressable style={styles.primaryButton} onPress={createProject}><Text style={styles.primaryButtonText}>{saving ? "Saving project…" : "Create video project"}</Text><Ionicons name="arrow-forward" size={18} color={AVIRA_COLORS.surface} /></Pressable><Pressable style={styles.backButton} onPress={() => setCreating(false)}><Text style={styles.backButtonText}>Back to creation types</Text></Pressable></View> : <View style={styles.list}>{options.map((item) => <Pressable key={item.title} style={styles.option} onPress={() => openOption(item.title)}><AviraMotionIcon kind={item.icon} size={48} accessibilityLabel={`${item.title} icon`} /><View style={styles.copy}><Text style={styles.optionTitle}>{item.title}</Text><Text style={styles.optionDetail}>{item.detail}</Text></View><Ionicons name="arrow-forward" size={20} color={AVIRA_COLORS.muted} /></Pressable>)}</View>}</View></ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { flex: 1, justifyContent: "space-between", padding: 16, paddingBottom: 10, gap: 10 }, header: { paddingTop: 4 }, eyebrow: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted, marginTop: 24 }, title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.obsidian, marginTop: 8 }, subtitle: { ...AVIRA_TYPE.bodyLG, color: AVIRA_COLORS.muted, marginTop: 12, maxWidth: 330 }, list: { flex: 1, justifyContent: "center", gap: 9, marginTop: 0 }, option: { flexDirection: "row", alignItems: "center", gap: 12, minHeight: 68, padding: 12, borderRadius: 16, borderWidth: 1, borderColor: AVIRA_COLORS.border, backgroundColor: AVIRA_COLORS.surface }, copy: { flex: 1 }, optionTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 16 }, optionDetail: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 4 }, form: { flex: 1, justifyContent: "center", gap: 9, marginTop: 0 }, fieldLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, letterSpacing: 1.5, marginTop: 10 }, input: { ...AVIRA_TYPE.bodyLG, color: AVIRA_COLORS.obsidian, backgroundColor: AVIRA_COLORS.surface, borderWidth: 1, borderColor: AVIRA_COLORS.border, borderRadius: 14, paddingHorizontal: 14, paddingVertical: 12 }, chipRow: { flexDirection: "row", flexWrap: "wrap", gap: 8 }, chip: { borderWidth: 1, borderColor: AVIRA_COLORS.border, backgroundColor: AVIRA_COLORS.surface, borderRadius: 999, paddingHorizontal: 13, paddingVertical: 10 }, chipSelected: { backgroundColor: AVIRA_COLORS.obsidian, borderColor: AVIRA_COLORS.obsidian }, chipText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, letterSpacing: 0.3 }, chipTextSelected: { color: AVIRA_COLORS.surface }, primaryButton: { marginTop: 16, borderRadius: 16, backgroundColor: AVIRA_COLORS.obsidian, paddingHorizontal: 16, paddingVertical: 15, flexDirection: "row", alignItems: "center", justifyContent: "space-between" }, primaryButtonText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.surface, letterSpacing: 0.8 }, backButton: { alignItems: "center", paddingVertical: 12 }, backButtonText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted, letterSpacing: 0.5 } });
