import { router } from "expo-router";
import { Ionicons } from "@expo/vector-icons";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS, AviraMicroMark } from "@/components/avira-brand";
import { AviraMotionIcon } from "@/components/avira-icons";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";

const options = [
  { title: "Video Edit", detail: "Multi-track timeline and keyframes", icon: "timeline" as const, route: "/editor/video" as const },
  { title: "Photo Edit", detail: "Adjust, crop, retouch, and enhance", icon: "crop" as const },
  { title: "Wallpaper", detail: "Design for lock and home screens", icon: "ai" as const },
  { title: "Blank Canvas", detail: "Start with your own dimensions", icon: "ai" as const },
];

export default function CreateScreen() {
  const feedback = useAviraFeedback();
  return <ScreenContainer style={styles.screen}><ScrollView contentContainerStyle={styles.content}><View style={styles.header}><AviraMicroMark size={40} /><Text style={styles.eyebrow}>NEW CREATION</Text><Text style={styles.title}>Choose your canvas.</Text><Text style={styles.subtitle}>A focused starting point for every kind of visual work.</Text></View><View style={styles.list}>{options.map((item) => <Pressable key={item.title} style={styles.option} onPressIn={() => feedback.trigger("tap")} onPress={() => item.route && router.push(item.route)}><AviraMotionIcon kind={item.icon} size={48} accessibilityLabel={`${item.title} icon`} /><View style={styles.copy}><Text style={styles.optionTitle}>{item.title}</Text><Text style={styles.optionDetail}>{item.detail}</Text></View><Ionicons name="arrow-forward" size={20} color={AVIRA_COLORS.muted} /></Pressable>)}</View></ScrollView></ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { padding: 22, paddingBottom: 120 }, header: { paddingTop: 18 }, eyebrow: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted, marginTop: 24 }, title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.obsidian, marginTop: 8 }, subtitle: { ...AVIRA_TYPE.bodyLG, color: AVIRA_COLORS.muted, marginTop: 12, maxWidth: 330 }, list: { gap: 12, marginTop: 34 }, option: { flexDirection: "row", alignItems: "center", gap: 14, padding: 16, borderRadius: 20, borderWidth: 1, borderColor: AVIRA_COLORS.border, backgroundColor: AVIRA_COLORS.surface }, copy: { flex: 1 }, optionTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 16 }, optionDetail: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 4 } });
