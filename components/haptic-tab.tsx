import type { BottomTabBarButtonProps } from "expo-router/js-tabs";
import { PlatformPressable } from "expo-router/react-navigation";
import { useAviraFeedback } from "@/components/avira-feedback";

export function HapticTab(props: BottomTabBarButtonProps) {
  const feedback = useAviraFeedback();
  return (
    <PlatformPressable
      {...props}
      onPressIn={(ev) => {
        feedback.trigger("select");
        props.onPressIn?.(ev);
      }}
    />
  );
}
