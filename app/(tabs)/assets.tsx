import { StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS } from "@/components/avira-brand";
import { AviraMotionIcon } from "@/components/avira-icons";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";

const items = [
  ["Media Import", "Local photos, video, and audio with proxy-ready metadata", "timeline"],
  ["Templates", "Layout systems and ready-to-edit designs", "timeline"],
  ["Stickers", "Expressive marks and illustrations", "ai"],
  ["Audio", "Music, beats, and sound effects", "timeline"],
  ["Presets", "Color, effects, and motion recipes", "crop"],
] as const;

export default function AssetsScreen() {
  return <ScreenContainer style={styles.screen}><View style={styles.content}><Text style={styles.eyebrow}>CREATIVE LIBRARY</Text><Text style={styles.title}>Assets</Text><Text style={styles.subtitle}>Everything you need to make the next idea feel finished.</Text><View style={styles.grid}>{items.map(([title, detail, icon]) => <View key={title} style={styles.card}><AviraMotionIcon kind={icon} size={48} accessibilityLabel={`${title} asset icon`} /><Text style={styles.cardTitle}>{title}</Text><Text style={styles.cardDetail}>{detail}</Text></View>)}</View></View></ScreenContainer>;
}

const styles = StyleSheet.create({ screen: { backgroundColor: AVIRA_COLORS.paper }, content: { padding: 22, paddingTop: 30 }, eyebrow: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.muted }, title: { ...AVIRA_TYPE.displayXL, color: AVIRA_COLORS.obsidian, marginTop: 8 }, subtitle: { ...AVIRA_TYPE.bodyLG, color: AVIRA_COLORS.muted, marginTop: 10 }, grid: { flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 30 }, card: { width: "48%", minHeight: 155, borderRadius: 20, padding: 17, backgroundColor: AVIRA_COLORS.surface, borderWidth: 1, borderColor: AVIRA_COLORS.border }, cardTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 16, marginTop: 22 }, cardDetail: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 6 } });
