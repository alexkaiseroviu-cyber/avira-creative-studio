import { Pressable, type PressableProps } from "react-native";
import { useAviraFeedback } from "@/components/avira-feedback";

export function HapticTab({ onPressIn, ...props }: PressableProps) {
  const feedback = useAviraFeedback();
  return <Pressable {...props} onPressIn={(event) => { feedback.trigger("select"); onPressIn?.(event); }} />;
}
