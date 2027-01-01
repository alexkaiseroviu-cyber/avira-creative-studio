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
  "chevron.left": "m15 4 1.4 1.4L9.8 12l6.6 6.6L15 20l-8-8 8-8Z",
  "xmark": "M5 5l14 14M19 5 5 19",
  "arrow.uturn.backward": "M9 14 4 9l5-5M4 9h10a6 6 0 0 1 0 12h-3",
  "arrow.uturn.forward": "M15 14l5-5-5-5M20 9H10a6 6 0 0 0 0 12h3",
  "iphone": "M7 2h10a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2Zm5 17h.01",
  "slider.horizontal.3": "M4 7h9M17 7h3M4 12h3M11 12h9M4 17h11M19 17h1",
  "sparkles": "M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8L12 3Zm7 11 .9 2.6L21.5 17l-2.6.9L18 20.5l-.9-2.6L14.5 17l2.6-.9L18 14Z",
  "crop": "M6 2v14h14M2 6h14v14",
  "photo.on.rectangle.angled": "M6 3h13a1 1 0 0 1 1 1v11h-2V5H6V3Zm12 17H5a1 1 0 0 1-1-1V8a1 1 0 0 1 1-1h13a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1Zm-8-3 2.5-3 2 2.3 1.3-1.4 2.2 2.6",
  "video": "M2 7a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V7Zm13 3.5L21 7v10l-6-3.5",
  "sun.max": "M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8ZM12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4",
  "circle.lefthalf.filled": "M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm0 2v16a8 8 0 0 1 0-16Z",
  "plus.circle": "M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20Zm5 11h-4v4h-2v-4H7v-2h4V7h2v4h4v2Z",
  "lightbulb": "M9 18h6M10 22h4M12 2a7 7 0 0 0-4 12.7c.6.5 1 1.4 1 2.3h6c0-.9.4-1.8 1-2.3A7 7 0 0 0 12 2Z",
  "drop": "M12 2s6 6.5 6 11a6 6 0 0 1-12 0c0-4.5 6-11 6-11Z",
  "drop.halffilled": "M12 2s6 6.5 6 11a6 6 0 0 1-12 0c0-4.5 6-11 6-11Zm0 4v13a4 4 0 0 0 0-8Z",
  "grain": "M4 4h3v3H4V4Zm7 0h3v3h-3V4Zm7 0h3v3h-3V4ZM4 11h3v3H4v-3Zm7 0h3v3h-3v-3Zm7 0h3v3h-3v-3ZM4 18h3v3H4v-3Zm7 0h3v3h-3v-3Zm7 0h3v3h-3v-3Z",
  "play.fill": "M7 4l13 8-13 8V4Z",
  "pause.fill": "M7 4h3.5v16H7V4Zm6.5 0H17v16h-3.5V4Z",
  "repeat": "M17 2.5 21 6.5 17 10.5V8H8a3 3 0 0 0-3 3v1H3v-1a5 5 0 0 1 5-5h9V2.5ZM7 21.5 3 17.5l4-4V16h9a3 3 0 0 0 3-3v-1h2v1a5 5 0 0 1-5 5H7v3.5Z",
  "speaker.wave.2.fill": "M3 9v6h4l6 5V4L7 9H3Zm12.5 3a3.5 3.5 0 0 0-2-3.2v6.4a3.5 3.5 0 0 0 2-3.2Zm-2-7.5v2.1a5.5 5.5 0 0 1 0 10.8v2.1a7.5 7.5 0 0 0 0-15Z",
  "speaker.slash.fill": "M3 9v6h4l6 5V4L7 9H3Zm12.6 3 2.8-2.8M18.4 12l-2.8-2.8M15.6 14.8l2.8 2.8M18.4 12l-2.8 2.8",
  "lock": "M6 11V8a6 6 0 0 1 12 0v3M5 11h14v10H5V11Zm7 3v4",
  "lock.open": "M6 11V8a6 6 0 0 1 11.8-1.5M5 11h14v10H5V11Zm7 3v4",
  "square.and.arrow.down": "M12 3v12M7 10l5 5 5-5M4 21h16",
  "square.and.arrow.up": "M12 15V3M7 8l5-5 5 5M4 21h16",
  "rectangle.grid.3x2": "M3 5h18v14H3V5Zm6 0v14M15 5v14M3 12h18",
  "viewfinder": "M3 7V3h4M17 3h4v4M21 17v4h-4M7 21H3v-4M3 12h18",

};

const FILLED_SYMBOLS = new Set<IconSymbolName>([
  "house.fill",
  "folder.fill",
  "plus.circle.fill",
  "paperplane.fill", "circle.lefthalf.filled", "play.fill", "pause.fill", "speaker.wave.2.fill", "speaker.slash.fill",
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
