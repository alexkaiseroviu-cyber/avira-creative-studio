import { Linking, Pressable, Text, type PressableProps } from "react-native";

type Props = PressableProps & { href: string; children: string };

export function ExternalLink({ href, children, onPress, ...rest }: Props) {
  return <Pressable accessibilityRole="link" onPress={(event) => { onPress?.(event); void Linking.openURL(href); }} {...rest}><Text>{children}</Text></Pressable>;
}
