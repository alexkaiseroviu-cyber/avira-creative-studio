import { Ionicons } from "@expo/vector-icons";
import { router } from "@/lib/navigation/router";
import { Switch, Pressable, StyleSheet, Text, View } from "react-native";
import { AVIRA_COLORS } from "@/components/avira-brand";
import { ScreenContainer } from "@/components/screen-container";
import { useAviraFeedback } from "@/components/avira-feedback";
import { AVIRA_TYPE } from "@/constants/typography";

export default function FeedbackSettingsScreen() {
  const feedback = useAviraFeedback();
  const { preferences } = feedback;
  const volumePercent = Math.round(preferences.soundVolume * 100);

  return (
    <ScreenContainer style={styles.screen}>
      <View style={styles.content}>
        <View style={styles.header}>
          <Pressable accessibilityRole="button" accessibilityLabel="Go back" onPress={() => router.back()} style={styles.backButton}>
            <Ionicons name="chevron-back" size={22} color={AVIRA_COLORS.obsidian} />
          </Pressable>
          <Text style={styles.eyebrow}>WORKSPACE PREFERENCES</Text>
          <Text style={styles.title}>Feedback & interaction</Text>
          <Text style={styles.subtitle}>Tune how AVIRA responds to your actions. These preferences are stored on this device.</Text>
        </View>

        <View style={styles.section}>
          <View style={styles.sectionHeading}>
            <View style={styles.iconBox}><Ionicons name="hand-left-outline" size={20} color={AVIRA_COLORS.accentStart} /></View>
            <View style={styles.headingCopy}>
              <Text style={styles.sectionTitle}>Haptic feedback</Text>
              <Text style={styles.sectionDetail}>Tactile confirmation for meaningful actions</Text>
            </View>
            <Switch
              value={preferences.hapticsEnabled}
              onValueChange={feedback.setHapticsEnabled}
              trackColor={{ false: AVIRA_COLORS.border, true: AVIRA_COLORS.accentStart }}
              thumbColor={AVIRA_COLORS.surface}
              accessibilityLabel="Haptic feedback"
            />
          </View>
          <Text style={styles.explainer}>Selection, commit, success, warning, and error actions use platform-specific tactile feedback. Continuous gestures stay quiet.</Text>
          <Pressable accessibilityRole="button" onPress={feedback.previewHaptic} style={styles.testButton}>
            <Ionicons name="pulse-outline" size={17} color={AVIRA_COLORS.obsidian} />
            <Text style={styles.testButtonText}>Test haptic feedback</Text>
          </Pressable>
        </View>

        <View style={styles.section}>
          <View style={styles.sectionHeading}>
            <View style={styles.iconBox}><Ionicons name="volume-medium-outline" size={20} color={AVIRA_COLORS.accentStart} /></View>
            <View style={styles.headingCopy}>
              <Text style={styles.sectionTitle}>Interface sounds</Text>
              <Text style={styles.sectionDetail}>Quiet, short confirmation sounds</Text>
            </View>
            <Switch
              value={preferences.soundsEnabled}
              onValueChange={feedback.setSoundsEnabled}
              trackColor={{ false: AVIRA_COLORS.border, true: AVIRA_COLORS.accentStart }}
              thumbColor={AVIRA_COLORS.surface}
              accessibilityLabel="Interface sound effects"
            />
          </View>
          <Text style={styles.explainer}>Distinct, short tonal cues identify taps, selections, tool commits, successful actions, warnings, and errors. New cues replace earlier playback; continuous gestures remain silent.</Text>
          <View style={styles.volumeRow}>
            <Text style={styles.volumeLabel}>SOUND LEVEL</Text>
            <Text style={styles.volumeValue}>{volumePercent}%</Text>
          </View>
          <View style={styles.volumeControls}>
            <Pressable accessibilityRole="button" accessibilityLabel="Decrease sound volume" disabled={volumePercent <= 0} onPress={() => feedback.setSoundVolume(Math.max(0, preferences.soundVolume - 0.1))} style={styles.volumeButton}>
              <Ionicons name="remove" size={19} color={AVIRA_COLORS.obsidian} />
            </Pressable>
            <View style={styles.volumeTrack}><View style={[styles.volumeFill, { width: `${volumePercent}%` }]} /></View>
            <Pressable accessibilityRole="button" accessibilityLabel="Increase sound volume" disabled={volumePercent >= 100} onPress={() => feedback.setSoundVolume(Math.min(1, preferences.soundVolume + 0.1))} style={styles.volumeButton}>
              <Ionicons name="add" size={19} color={AVIRA_COLORS.obsidian} />
            </Pressable>
          </View>
          <Pressable accessibilityRole="button" onPress={feedback.previewSound} style={styles.testButton}>
            <Ionicons name="play-outline" size={17} color={AVIRA_COLORS.obsidian} />
            <Text style={styles.testButtonText}>Preview interface sound</Text>
          </Pressable>
        </View>

        <View style={styles.note}>
          <Ionicons name="information-circle-outline" size={18} color={AVIRA_COLORS.muted} />
          <Text style={styles.noteText}>Haptics are available on supported iOS and Android devices. Web previews remain silent. Device-level mute and accessibility settings may also affect feedback.</Text>
        </View>
      </View>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: AVIRA_COLORS.paper },
  content: { flex: 1, paddingHorizontal: 16, paddingTop: 8, paddingBottom: 10, justifyContent: "center" },
  header: { paddingTop: 2, marginBottom: 12 },
  backButton: { width: 40, height: 40, borderRadius: 14, alignItems: "center", justifyContent: "center", backgroundColor: AVIRA_COLORS.surface, borderWidth: 1, borderColor: AVIRA_COLORS.border, marginBottom: 22 },
  eyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, letterSpacing: 1.5 },
  title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.obsidian, marginTop: 8 },
  subtitle: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 9, lineHeight: 21 },
  section: { backgroundColor: AVIRA_COLORS.surface, borderColor: AVIRA_COLORS.border, borderWidth: 1, borderRadius: 18, padding: 13, marginBottom: 9 },
  sectionHeading: { flexDirection: "row", alignItems: "center", gap: 11 },
  iconBox: { width: 38, height: 38, borderRadius: 13, alignItems: "center", justifyContent: "center", backgroundColor: AVIRA_COLORS.arctic },
  headingCopy: { flex: 1 },
  sectionTitle: { ...AVIRA_TYPE.headingMD, color: AVIRA_COLORS.obsidian, fontSize: 16 },
  sectionDetail: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, marginTop: 3 },
  explainer: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, lineHeight: 17, marginTop: 8 },
  testButton: { minHeight: 42, borderRadius: 12, borderWidth: 1, borderColor: AVIRA_COLORS.border, backgroundColor: AVIRA_COLORS.paper, paddingHorizontal: 13, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 8, marginTop: 9 },
  testButtonText: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian },
  volumeRow: { flexDirection: "row", justifyContent: "space-between", alignItems: "center", marginTop: 18 },
  volumeLabel: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.muted, letterSpacing: 1.2 },
  volumeValue: { ...AVIRA_TYPE.labelMD, color: AVIRA_COLORS.obsidian, fontVariant: ["tabular-nums"] },
  volumeControls: { flexDirection: "row", alignItems: "center", gap: 12, marginTop: 9 },
  volumeButton: { width: 34, height: 34, borderRadius: 11, backgroundColor: AVIRA_COLORS.arctic, alignItems: "center", justifyContent: "center" },
  volumeTrack: { flex: 1, height: 6, borderRadius: 99, backgroundColor: AVIRA_COLORS.border, overflow: "hidden" },
  volumeFill: { height: "100%", borderRadius: 99, backgroundColor: AVIRA_COLORS.accentStart },
  note: { flexDirection: "row", alignItems: "flex-start", gap: 9, paddingHorizontal: 3, paddingTop: 7 },
  noteText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.muted, lineHeight: 18, flex: 1 },
});
