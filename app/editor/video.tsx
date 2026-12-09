import { Ionicons } from "@expo/vector-icons";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { router } from "@/lib/navigation/router";
import { AVIRA_OLED_COLORS as AVIRA_COLORS, AviraSectorMark } from "@/components/avira-brand";
import { useAviraFeedback } from "@/components/avira-feedback";
import { ScreenContainer } from "@/components/screen-container";
import { AVIRA_TYPE } from "@/constants/typography";

export default function VideoEditorScreen() {
  const feedback = useAviraFeedback();

  return (
    <ScreenContainer edges={["top", "left", "right", "bottom"]} style={styles.screen}>
      <View style={styles.header}>
        <Pressable
          accessibilityLabel="Close video editor"
          onPress={() => {
            feedback.trigger("tap");
            router.back();
          }}
          hitSlop={12}
          style={styles.iconButton}
        >
          <Ionicons name="close" size={22} color={AVIRA_COLORS.ivory} />
        </Pressable>
        <View style={styles.headerTitle}>
          <AviraSectorMark sector="video" size={30} color={AVIRA_COLORS.platinum} accent={AVIRA_COLORS.ivory} />
          <View>
            <Text style={styles.headerKicker}>A.V.I.R.A. / VIDEO</Text>
            <Text style={styles.headerDocument}>Timeline Studio</Text>
          </View>
        </View>
      </View>

      <View style={styles.content}>
        <Text style={styles.eyebrow}>VIDEO STUDIO / LOCAL</Text>
        <Text style={styles.title}>Timeline editor</Text>
        <Text style={styles.body}>
          The bare React Native video timeline is being brought up on the new media bridge.
          Playback, scrubbing, and export use the native AVIRAMediaCore path once the
          composition player is wired for this screen.
        </Text>
        <View style={styles.note}>
          <Ionicons name="information-circle-outline" size={16} color={AVIRA_COLORS.platinum} />
          <Text style={styles.noteText}>
            Navigation, feedback, and the native bridge are live. Full multi-track editing
            returns in the next migration step.
          </Text>
        </View>
      </View>
    </ScreenContainer>
  );
}

const styles = StyleSheet.create({
  screen: { backgroundColor: AVIRA_COLORS.obsidian },
  header: {
    minHeight: 68,
    paddingHorizontal: 16,
    flexDirection: "row",
    alignItems: "center",
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: AVIRA_COLORS.nightBorder,
  },
  iconButton: { width: 44, height: 44, alignItems: "center", justifyContent: "center" },
  headerTitle: { flexDirection: "row", alignItems: "center", gap: 8, flexGrow: 1, marginLeft: 4 },
  headerKicker: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.platinum, letterSpacing: 1.35 },
  headerDocument: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.mutedOnDark, marginTop: 2 },
  content: { flex: 1, paddingHorizontal: 20, paddingVertical: 24, gap: 12 },
  eyebrow: { ...AVIRA_TYPE.labelSM, color: AVIRA_COLORS.mutedOnDark, letterSpacing: 1.6 },
  title: { ...AVIRA_TYPE.displayLG, color: AVIRA_COLORS.ivory, fontSize: 32 },
  body: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.pearl, lineHeight: 22 },
  note: {
    flexDirection: "row",
    gap: 8,
    alignItems: "flex-start",
    marginTop: 8,
    padding: 14,
    borderRadius: 14,
    backgroundColor: AVIRA_COLORS.carbonFiber,
    borderWidth: 1,
    borderColor: AVIRA_COLORS.nightBorder,
  },
  noteText: { ...AVIRA_TYPE.bodyMD, color: AVIRA_COLORS.pearl, flex: 1, lineHeight: 20 },
});
