import Svg, { Path } from "react-native-svg";
import { type ColorValue, type StyleProp, type ViewStyle } from "react-native";

type IconSymbolName =
  | "house.fill"
  | "paperplane.fill"
  | "chevron.left.forwardslash.chevron.right"
  | "chevron.right";

type SymbolWeight = "ultraLight" | "thin" | "light" | "regular" | "medium" | "semibold" | "bold" | "heavy" | "black";

const PATHS: Record<IconSymbolName, string> = {
  "house.fill": "M12 3 2.5 11h2.7v9h5.1v-5.8h3.4V20h5.1v-9h2.7L12 3Z",
  "paperplane.fill": "M21.7 2.3 14.2 21c-.3.8-1.4.8-1.7 0l-3.1-7.4-7.4-3.1c-.8-.3-.8-1.4 0-1.7l18.7-7.5c.7-.3 1.3.3 1 1ZM10.7 12.1l2.2 5.2 5.2-13-13 5.2 5.2 2.2 6.1-6.1-5.5 6.5Z",
  "chevron.left.forwardslash.chevron.right": "M8.2 5.6 2 12l6.2 6.4 1.4-1.4L4.8 12l4.8-5-1.4-1.4Zm7.6 0L14.4 7l4.8 5-4.8 5 1.4 1.4L22 12l-6.2-6.4ZM13.8 3l-4 18h1.8l4-18h-1.8Z",
  "chevron.right": "m9 4-1.4 1.4 6.6 6.6-6.6 6.6L9 20l8-8-8-8Z",
};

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
  const strokeWidth = weight === "bold" || weight === "black" || weight === "heavy" ? 1.8 : weight === "light" || weight === "thin" ? 1.2 : 1.5;
  return (
    <Svg width={size} height={size} viewBox="0 0 24 24" style={style}>
      <Path d={PATHS[name]} fill={name === "house.fill" || name === "paperplane.fill" ? color : "none"} stroke={name === "house.fill" || name === "paperplane.fill" ? "none" : color} strokeWidth={strokeWidth} strokeLinecap="round" strokeLinejoin="round" />
    </Svg>
  );
}
