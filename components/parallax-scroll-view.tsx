import type { PropsWithChildren, ReactElement } from "react";
import { View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { useColors } from "@/hooks/use-colors";

const HEADER_HEIGHT = 250;

type Props = PropsWithChildren<{
  headerImage: ReactElement;
  headerBackgroundColor?: string;
}>;

/**
 * Fixed-viewport header composition retained for legacy call sites.
 * Content is deliberately not scrollable; callers must page or navigate
 * between bounded content panels instead of placing an unbounded list here.
 */
export default function ParallaxScrollView({
  children,
  headerImage,
  headerBackgroundColor,
}: Props) {
  const colors = useColors();
  const insets = useSafeAreaInsets();
  const headerHeight = HEADER_HEIGHT + insets.top;

  return (
    <View
      style={{
        backgroundColor: colors.background,
        flex: 1,
        paddingLeft: insets.left,
        paddingRight: insets.right,
        paddingBottom: insets.bottom,
      }}
    >
      <View
        style={{
          overflow: "hidden",
          backgroundColor: headerBackgroundColor ?? colors.primary,
          height: headerHeight,
          paddingTop: insets.top,
        }}
      >
        {headerImage}
      </View>
      <View className="flex-1 p-8 gap-4 overflow-hidden bg-background">
        {children}
      </View>
    </View>
  );
}
