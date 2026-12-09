import React from "react";
import {
  requireNativeComponent,
  type ColorValue,
  type StyleProp,
  type ViewStyle,
} from "react-native";

type IconSymbolName =
  | "house.fill"
  | "paperplane.fill"
  | "chevron.left.forwardslash.chevron.right"
  | "chevron.right";

type SymbolWeight = "ultraLight" | "thin" | "light" | "regular" | "medium" | "semibold" | "bold" | "heavy" | "black";

type NativeSymbolProps = {
  symbolName: IconSymbolName;
  pointSize: number;
  weight: SymbolWeight;
  symbolTintColor: ColorValue;
  style?: StyleProp<ViewStyle>;
};

const NativeSFSymbol = requireNativeComponent<NativeSymbolProps>("AVIRASF_SymbolView");

export function IconSymbol({
  name,
  size = 24,
  color,
  style,
  weight = "regular",
}: {
  name: IconSymbolName;
  size?: number;
  color: ColorValue;
  style?: StyleProp<ViewStyle>;
  weight?: SymbolWeight;
}) {
  return (
    <NativeSFSymbol
      symbolName={name}
      pointSize={size}
      weight={weight}
      symbolTintColor={color}
      style={[{ width: size, height: size }, style]}
      accessible={false}
    />
  );
}
