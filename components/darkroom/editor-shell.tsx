import type { ReactNode } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import Animated, { useAnimatedStyle, useSharedValue, withSpring } from "react-native-reanimated";
import { useEffect } from "react";
import { Darkroom, darkroomFont, darkroomRadius, darkroomSpring } from "@/constants/darkroom";
import { useAviraFeedback } from "@/components/avira-feedback";
import { IconSymbol } from "@/components/ui/icon-symbol";
import type { IconSymbolName } from "@/components/ui/icon-symbol.types";

/** Minimal top bar: wordmark left, subtle actions, white Export pill right. */
export function DarkroomTopBar({
  title,
  onClose,
  onUndo,
  onRedo,
  canUndo,
  canRedo,
  onLockPreview,
  lockPreview,
  exportLabel = "Export",
  onExport,
  exportDisabled,
}: {
  title: string;
  onClose?: () => void;
  onUndo?: () => void;
  onRedo?: () => void;
  canUndo?: boolean;
  canRedo?: boolean;
  onLockPreview?: () => void;
  lockPreview?: boolean;
  exportLabel?: string;
  onExport?: () => void;
  exportDisabled?: boolean;
}) {
  const feedback = useAviraFeedback();
  return (
    <View style={styles.topBar}>
      {onClose ? (
        <Pressable accessibilityRole="button" accessibilityLabel="Close editor" hitSlop={8} style={styles.iconButton} onPress={() => { feedback.trigger("select"); onClose(); }}>
          <IconSymbol name="chevron.left" size={22} color={Darkroom.ink} weight="regular" />
        </Pressable>
      ) : null}
      <Text style={styles.wordmark} numberOfLines={1}>{title}</Text>
      <View style={styles.spacer} />
      {onUndo ? (
        <Pressable accessibilityRole="button" accessibilityLabel="Undo" accessibilityState={{ disabled: !canUndo }} disabled={!canUndo} style={[styles.iconButton, !canUndo && styles.iconDisabled]} onPress={() => { feedback.trigger("commit"); onUndo(); }}>
          <IconSymbol name="arrow.uturn.backward" size={18} color={Darkroom.ink} weight="regular" />
        </Pressable>
      ) : null}
      {onRedo ? (
        <Pressable accessibilityRole="button" accessibilityLabel="Redo" accessibilityState={{ disabled: !canRedo }} disabled={!canRedo} style={[styles.iconButton, !canRedo && styles.iconDisabled]} onPress={() => { feedback.trigger("commit"); onRedo(); }}>
          <IconSymbol name="arrow.uturn.forward" size={18} color={Darkroom.ink} weight="regular" />
        </Pressable>
      ) : null}
      {onLockPreview ? (
        <Pressable accessibilityRole="button" accessibilityLabel="Toggle Lock Screen preview" accessibilityState={{ selected: !!lockPreview }} style={styles.iconButton} onPress={() => { feedback.trigger("commit"); onLockPreview(); }}>
          <IconSymbol name="iphone" size={19} color={lockPreview ? Darkroom.ink : Darkroom.inkMuted} weight="regular" />
        </Pressable>
      ) : null}
      {onExport ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={exportLabel}
          accessibilityState={{ disabled: !!exportDisabled }}
          disabled={exportDisabled}
          style={[styles.exportPill, exportDisabled && styles.iconDisabled]}
          onPress={() => { feedback.trigger("commit"); onExport(); }}
        >
          <Text style={styles.exportText}>{exportLabel}</Text>
        </Pressable>
      ) : null}
    </View>
  );
}

/** Centered Wallpaper · Photo · Video pill with a sliding white capsule. */
export function ModeSwitcher<T extends string>({
  options,
  value,
  onChange,
  label,
}: {
  options: readonly { value: T; label: string }[];
  value: T;
  onChange: (value: T) => void;
  label: string;
}) {
  const feedback = useAviraFeedback();
  const index = Math.max(0, options.findIndex((o) => o.value === value));
  const progress = useSharedValue(index);
  useEffect(() => {
    progress.value = withSpring(index, darkroomSpring);
  }, [index, progress]);
  const pillStyle = useAnimatedStyle(() => ({
    transform: [{ translateX: `${progress.value * 100}%` }],
  }));
  const count = options.length;
  return (
    <View style={styles.switcherWrap}>
      <View style={styles.switcher} accessible accessibilityRole="tablist" accessibilityLabel={label}>
        <Animated.View style={[styles.switcherPill, pillStyle, { width: `${100 / count}%` }]} />
        {options.map((option) => {
          const active = option.value === value;
          return (
            <Pressable
              key={option.value}
              accessible
              accessibilityRole="tab"
              accessibilityState={{ selected: active }}
              accessibilityLabel={option.label}
              style={styles.switcherSegment}
              onPress={() => { feedback.trigger("commit"); onChange(option.value); }}
            >
              <Text style={[styles.switcherText, active && styles.switcherTextActive]}>{option.label}</Text>
            </Pressable>
          );
        })}
      </View>
    </View>
  );
}

/** Single-row monochrome tool strip with a sliding underline indicator. */
export function ToolStrip<T extends string>({
  tools,
  value,
  onChange,
}: {
  tools: readonly { value: T; label: string; symbol: IconSymbolName }[];
  value: T;
  onChange: (value: T) => void;
}) {
  const feedback = useAviraFeedback();
  const index = Math.max(0, tools.findIndex((t) => t.value === value));
  const progress = useSharedValue(index);
  useEffect(() => {
    progress.value = withSpring(index, darkroomSpring);
  }, [index, progress]);
  const underlineStyle = useAnimatedStyle(() => ({
    transform: [{ translateX: `${progress.value * 100}%` }],
  }));
  return (
    <View style={styles.toolStrip} accessible accessibilityRole="tablist" accessibilityLabel="Editor tools">
      <Animated.View style={[styles.toolUnderlineTrack, { width: `${100 / tools.length}%` }, underlineStyle]} />
      {tools.map((tool) => {
        const active = tool.value === value;
        return (
          <Pressable
            key={tool.value}
            accessible
            accessibilityRole="tab"
            accessibilityState={{ selected: active }}
            accessibilityLabel={tool.label}
            style={styles.toolButton}
            onPress={() => { feedback.trigger("select"); onChange(tool.value); }}
          >
            <IconSymbol name={tool.symbol} size={21} color={active ? Darkroom.ink : Darkroom.inkMuted} weight={active ? "semibold" : "regular"} />
            <Text style={[styles.toolLabel, active ? styles.toolLabelActive : styles.toolLabelMuted]}>{tool.label}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}

/** Bottom-anchored dark sheet with drag handle, swipe-to-dismiss, native detent feel. */
export function DarkroomSheet({
  visible,
  onClose,
  title,
  children,
}: {
  visible: boolean;
  onClose: () => void;
  title: string;
  children: ReactNode;
}) {
  const translateY = useSharedValue(600);
  useEffect(() => {
    translateY.value = withSpring(visible ? 0 : 600, darkroomSpring);
  }, [visible, translateY]);
  const sheetStyle = useAnimatedStyle(() => ({ transform: [{ translateY: translateY.value }] }));
  if (!visible) return null;
  return (
    <View style={styles.sheetScrim} accessibilityViewIsModal>
      <Pressable style={StyleSheet.absoluteFill} accessibilityLabel="Dismiss" onPress={onClose} />
      <Animated.View style={[styles.sheet, sheetStyle]}>
        <View style={styles.handle} />
        <View style={styles.sheetHeader}>
          <Text style={styles.sheetTitle}>{title}</Text>
          <Pressable accessibilityRole="button" accessibilityLabel="Close sheet" hitSlop={10} style={styles.sheetClose} onPress={onClose}>
            <IconSymbol name="xmark" size={13} color={Darkroom.ink} weight="semibold" />
          </Pressable>
        </View>
        {children}
      </Animated.View>
    </View>
  );
}

const styles = StyleSheet.create({
  topBar: { flexDirection: "row", alignItems: "center", gap: 4, paddingHorizontal: 10, minHeight: 52 },
  wordmark: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 17, fontWeight: "600", letterSpacing: -0.3, flexShrink: 1 },
  spacer: { flex: 1 },
  iconButton: { width: 44, height: 44, alignItems: "center", justifyContent: "center", borderRadius: 22 },
  iconDisabled: { opacity: 0.3 },
  exportPill: { backgroundColor: Darkroom.ink, borderRadius: darkroomRadius.pill, paddingHorizontal: 16, height: 36, alignItems: "center", justifyContent: "center", marginLeft: 4 },
  exportText: { color: Darkroom.onInk, fontFamily: darkroomFont.sans, fontSize: 14, fontWeight: "600" },
  switcherWrap: { alignItems: "center", paddingHorizontal: 20, paddingTop: 8 },
  switcher: { flexDirection: "row", width: "100%", maxWidth: 330, backgroundColor: Darkroom.surface2, borderWidth: StyleSheet.hairlineWidth, borderColor: Darkroom.hairline, borderRadius: darkroomRadius.pill, padding: 3 },
  switcherPill: { position: "absolute", top: 3, bottom: 3, left: 3, backgroundColor: Darkroom.ink, borderRadius: darkroomRadius.pill },
  switcherSegment: { flex: 1, height: 36, alignItems: "center", justifyContent: "center", zIndex: 1 },
  switcherText: { color: Darkroom.inkMuted, fontFamily: darkroomFont.sans, fontSize: 13, fontWeight: "500" },
  switcherTextActive: { color: Darkroom.onInk, fontWeight: "600" },
  toolStrip: { flexDirection: "row", borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: Darkroom.hairline, backgroundColor: Darkroom.surface1 },
  toolUnderlineTrack: { position: "absolute", top: 0, height: 2, backgroundColor: Darkroom.ink, borderRadius: 1 },
  toolButton: { flex: 1, minHeight: 52, alignItems: "center", justifyContent: "center", gap: 3, paddingVertical: 7 },
  toolLabel: { fontFamily: darkroomFont.sans, fontSize: 10, lineHeight: 13 },
  toolLabelActive: { color: Darkroom.ink, fontWeight: "600" },
  toolLabelMuted: { color: Darkroom.inkMuted },
  sheetScrim: { ...StyleSheet.absoluteFill, backgroundColor: "rgba(0,0,0,0.55)", justifyContent: "flex-end", zIndex: 50 },
  sheet: { backgroundColor: "#141416", borderTopLeftRadius: darkroomRadius.sheet, borderTopRightRadius: darkroomRadius.sheet, borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: Darkroom.hairlineStrong, paddingHorizontal: 20, paddingTop: 8, paddingBottom: 28, maxHeight: "82%" },
  handle: { alignSelf: "center", width: 40, height: 5, borderRadius: 3, backgroundColor: "rgba(255,255,255,0.25)", marginBottom: 14 },
  sheetHeader: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", marginBottom: 12 },
  sheetTitle: { color: Darkroom.ink, fontFamily: darkroomFont.sans, fontSize: 17, fontWeight: "600" },
  sheetClose: { width: 32, height: 32, borderRadius: 16, backgroundColor: "rgba(255,255,255,0.1)", alignItems: "center", justifyContent: "center" },
});
