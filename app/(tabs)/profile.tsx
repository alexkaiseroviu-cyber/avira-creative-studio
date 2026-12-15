import { Ionicons } from "@expo/vector-icons";
import { router } from "@/lib/navigation/router";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { AviraMicroMark, AVIRA_COLORS } from "@/components/avira-brand";
import { ScreenContainer } from "@/components/screen-container";
import { VectraProductStamp } from "@/components/vectra-brand";
import { PARENT_COMPANY_NAME, PRODUCT_EXPANSION, PRODUCT_NAME } from "@/constants/brand";

export default function ProfileScreen() {
  return (
    <ScreenContainer style={styles.screen}>
      <View style={styles.content}>
        <View style={styles.brand}>
          <AviraMicroMark size={68} />
          <Text style={styles.name}>{PRODUCT_NAME}</Text>
          <Text style={styles.role}>Creative Studio</Text>
          <Text style={styles.expansion}>{PRODUCT_EXPANSION}</Text>
          <VectraProductStamp />
        </View>

        <Pressable style={styles.launcherButton} onPress={() => router.push("/vectra")}>
          <Text style={styles.launcherEyebrow}>{PARENT_COMPANY_NAME}</Text>
          <Text style={styles.launcherTitle}>Open application home</Text>
          <Text style={styles.launcherDetail}>Browse A.V.I.R.A. and future VECTRA products.</Text>
          <Text style={styles.launcherArrow}>→</Text>
        </Pressable>

        <Pressable accessibilityRole="button" onPress={() => router.push("/settings/feedback")} style={styles.settingsCard}>
          <View style={styles.settingsIcon}><Ionicons name="options-outline" size={21} color={AVIRA_COLORS.accentStart} /></View>
          <View style={styles.settingsCopy}>
            <Text style={styles.settingsTitle}>Feedback & interaction</Text>
            <Text style={styles.settingsDetail}>Configure haptics, interface sounds, and sound level</Text>
          </View>
          <Ionicons name="chevron-forward" size={19} color={AVIRA_COLORS.muted} />
        </Pressable>

        <View style={styles.card}>
          <Text style={styles.cardTitle}>Studio identity</Text>
          <View style={styles.row}><Text style={styles.rowLabel}>Interface theme</Text><Text style={styles.value}>System adaptive</Text></View>
          <View style={styles.row}><Text style={styles.rowLabel}>Creative workspace</Text><Text style={styles.value}>AVIRA</Text></View>
        </View>
      </View>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { backgroundColor: AVIRA_COLORS.paper },
  content: { padding: 22, paddingTop: 44 },
  brand: { alignItems: "center", paddingVertical: 26 },
  name: { color: AVIRA_COLORS.obsidian, fontSize: 24, fontWeight: "800", letterSpacing: 3, marginTop: 14 },
  role: { color: AVIRA_COLORS.muted, fontSize: 13, marginTop: 5 },
  expansion: { color: AVIRA_COLORS.muted, fontSize: 11, lineHeight: 16, marginTop: 10, maxWidth: 280, textAlign: "center" },
  launcherButton: { backgroundColor: AVIRA_COLORS.obsidian, borderRadius: 20, padding: 18, position: "relative" },
  launcherEyebrow: { color: AVIRA_COLORS.platinum, fontSize: 9, fontWeight: "800", letterSpacing: 1.5 },
  launcherTitle: { color: AVIRA_COLORS.surface, fontSize: 18, fontWeight: "800", marginTop: 9 },
  launcherDetail: { color: AVIRA_COLORS.platinum, fontSize: 12, lineHeight: 18, marginTop: 5, maxWidth: 260 },
  launcherArrow: { color: AVIRA_COLORS.surface, fontSize: 28, position: "absolute", right: 18, top: 27 },
  settingsCard: { alignItems: "center", backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderWidth: 1, borderRadius: 18, flexDirection: "row", gap: 12, marginTop: 16, padding: 15 },
  settingsIcon: { alignItems: "center", backgroundColor: AVIRA_COLORS.arctic, borderRadius: 13, height: 42, justifyContent: "center", width: 42 },
  settingsCopy: { flex: 1 },
  settingsTitle: { color: AVIRA_COLORS.obsidian, fontSize: 14, fontWeight: "800" },
  settingsDetail: { color: AVIRA_COLORS.muted, fontSize: 11, lineHeight: 16, marginTop: 4 },
  card: { backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderRadius: 20, borderWidth: 1, marginTop: 18, padding: 18 },
  cardTitle: { color: AVIRA_COLORS.obsidian, fontSize: 16, fontWeight: "800", marginBottom: 15 },
  row: { alignItems: "center", borderTopColor: AVIRA_COLORS.border, borderTopWidth: 1, flexDirection: "row", justifyContent: "space-between", paddingVertical: 12 },
  rowLabel: { color: AVIRA_COLORS.muted, fontSize: 13 },
  value: { color: AVIRA_COLORS.obsidian, fontWeight: "800" },
});
