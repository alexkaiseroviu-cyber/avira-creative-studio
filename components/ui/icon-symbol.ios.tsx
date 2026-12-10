import {
  requireNativeComponent,
  type ColorValue,
  type StyleProp,
  type ViewProps,
  type ViewStyle,
} from "react-native";

export type IconSymbolName =
  | "house"
  | "house.fill"
  | "folder"
  | "folder.fill"
  | "plus.circle.fill"
  | "photo.on.rectangle"
  | "person.crop.circle"
  | "paperplane.fill"
  | "chevron.left.forwardslash.chevron.right"
  | "chevron.right";

export type SymbolWeight =
  | "ultraLight"
  | "thin"
  | "light"
  | "regular"
  | "medium"
  | "semibold"
  | "bold"
  | "heavy"
  | "black";

type NativeSymbolProps = ViewProps & {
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
      accessible={false}
      importantForAccessibility="no"
      symbolName={name}
      pointSize={size}
      weight={weight}
      symbolTintColor={color}
      style={[{ width: size, height: size }, style]}
    />
  );
}
