import Svg, { Circle, Path } from "react-native-svg";
import { type ColorValue, type StyleProp, type ViewStyle } from "react-native";
import type { IconSymbolName, SymbolWeight } from "./icon-symbol.types";

const PATHS: Record<IconSymbolName, string> = {
  "house": "M12 3 2.5 11h2.7v9h5.1v-5.8h3.4V20h5.1v-9h2.7L12 3Z",
  "house.fill": "M12 2.7 1.8 11.3h2.8V21h6v-6h2.8v6h6v-9.7h2.8L12 2.7Z",
  "folder": "M3 6.5h6l2 2H21v10.8H3V6.5Z",
  "folder.fill": "M2.5 6h6.7l2 2H21a1.5 1.5 0 0 1 1.5 1.5v9A1.5 1.5 0 0 1 21 20H3a1.5 1.5 0 0 1-1.5-1.5V7.5A1.5 1.5 0 0 1 3 6Z",
  "plus.circle.fill": "M12 1.8a10.2 10.2 0 1 0 0 20.4 10.2 10.2 0 0 0 0-20.4Zm5.2 11.3h-4.1v4.1h-2.2v-4.1H6.8v-2.2h4.1V6.8h2.2v4.1h4.1v2.2Z",
  "photo.on.rectangle": "M4 4.5h12.5v2H6v10.8H4V4.5Zm4 3.2h12.5v12.8H8V7.7Zm2 10.8h8.5l-2.8-3.6-2 2.3-1.3-1.4-2.4 2.7Zm6.3-6.2a1.3 1.3 0 1 0 0-2.6 1.3 1.3 0 0 0 0 2.6Z",
  "person.crop.circle": "M12 2.2a9.8 9.8 0 1 0 0 19.6 9.8 9.8 0 0 0 0-19.6ZM12 6.3a3 3 0 1 1 0 6 3 3 0 0 1 0-6Zm0 13.1a7.4 7.4 0 0 1-5.8-2.8 5.9 5.9 0 0 1 11.6 0 7.4 7.4 0 0 1-5.8 2.8Z",
  "paperplane.fill": "M21.7 2.3 14.2 21c-.3.8-1.4.8-1.7 0l-3.1-7.4-7.4-3.1c-.8-.3-.8-1.4 0-1.7l18.7-7.5c.7-.3 1.3.3 1 1ZM10.7 12.1l2.2 5.2 5.2-13-13 5.2 5.2 2.2 6.1-6.1-5.5 6.5Z",
  "chevron.left.forwardslash.chevron.right": "M8.2 5.6 2 12l6.2 6.4 1.4-1.4L4.8 12l4.8-5-1.4-1.4Zm7.6 0L14.4 7l4.8 5-4.8 5 1.4 1.4L22 12l-6.2-6.4ZM13.8 3l-4 18h1.8l4-18h-1.8Z",
  "chevron.right": "m9 4-1.4 1.4 6.6 6.6-6.6 6.6L9 20l8-8-8-8Z",
};

const FILLED_SYMBOLS = new Set<IconSymbolName>([
  "house.fill",
  "folder.fill",
  "plus.circle.fill",
  "paperplane.fill",
]);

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
  const strokeWidth =
    weight === "bold" || weight === "black" || weight === "heavy"
      ? 1.9
      : weight === "light" || weight === "ultraLight" || weight === "thin"
        ? 1.2
        : weight === "medium" || weight === "semibold"
          ? 1.65
          : 1.45;
  const filled = FILLED_SYMBOLS.has(name);

  return (
    <Svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      style={style}
      accessible={false}
      importantForAccessibility="no"
    >
      <Path
        d={PATHS[name]}
        fill={filled ? color : "none"}
        stroke={filled ? "none" : color}
        strokeWidth={strokeWidth}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </Svg>
  );
}
