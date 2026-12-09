import { NativeModules, Platform } from "react-native";
import { SESSION_TOKEN_KEY, USER_INFO_KEY } from "@/constants/oauth";

type NativeSecureStorage = {
  getSecureValue(key: string): Promise<string | null>;
  setSecureValue(key: string, value: string): Promise<boolean>;
  deleteSecureValue(key: string): Promise<boolean>;
};

function getNativeSecureStorage(): NativeSecureStorage {
  const module = NativeModules.AVIRAMediaCore as NativeSecureStorage | undefined;
  if (!module?.getSecureValue || !module?.setSecureValue || !module?.deleteSecureValue) {
    throw new Error("AVIRA native secure storage is unavailable.");
  }
  return module;
}

export type User = {
  id: number;
  openId: string;
  name: string | null;
  email: string | null;
  loginMethod: string | null;
  lastSignedIn: Date;
};

export async function getSessionToken(): Promise<string | null> {
  try {
    // Web platform uses cookie-based auth, no manual token management needed
    if (Platform.OS === "web") {
      console.log("[Auth] Web platform uses cookie-based auth, skipping token retrieval");
      return null;
    }

    // Use native secure storage for native
    console.log("[Auth] Getting session token...");
    const token = await getNativeSecureStorage().getSecureValue(SESSION_TOKEN_KEY);
    return token;
  } catch {
    console.error("[Auth] Failed to get session token");
    return null;
  }
}

export async function setSessionToken(token: string): Promise<void> {
  try {
    // Web platform uses cookie-based auth, no manual token management needed
    if (Platform.OS === "web") {
      console.log("[Auth] Web platform uses cookie-based auth, skipping token storage");
      return;
    }

    // Use native secure storage for native
    console.log("[Auth] Setting session token...");
    await getNativeSecureStorage().setSecureValue(SESSION_TOKEN_KEY, token);
    console.log("[Auth] Session token stored in native secure storage successfully");
  } catch (error) {
    console.error("[Auth] Failed to set session token");
    throw error;
  }
}

export async function removeSessionToken(): Promise<void> {
  try {
    // Web platform uses cookie-based auth, logout is handled by server clearing cookie
    if (Platform.OS === "web") {
      console.log("[Auth] Web platform uses cookie-based auth, skipping token removal");
      return;
    }

    // Use native secure storage for native
    console.log("[Auth] Removing session token...");
    await getNativeSecureStorage().deleteSecureValue(SESSION_TOKEN_KEY);
    console.log("[Auth] Session token removed from native secure storage successfully");
  } catch {
    console.error("[Auth] Failed to remove session token");
  }
}

export async function getUserInfo(): Promise<User | null> {
  try {
    console.log("[Auth] Getting user info...");

    let info: string | null = null;
    if (Platform.OS === "web") {
      // Use localStorage for web
      info = window.localStorage.getItem(USER_INFO_KEY);
    } else {
      // Use native secure storage for native
      info = await getNativeSecureStorage().getSecureValue(USER_INFO_KEY);
    }

    if (!info) {
      console.log("[Auth] No user info found");
      return null;
    }
    const user = JSON.parse(info);
    console.log("[Auth] User info retrieved");
    return user;
  } catch {
    console.error("[Auth] Failed to get user info");
    return null;
  }
}

export async function setUserInfo(user: User): Promise<void> {
  try {
    console.log("[Auth] Setting user info...");

    if (Platform.OS === "web") {
      // Use localStorage for web
      window.localStorage.setItem(USER_INFO_KEY, JSON.stringify(user));
      console.log("[Auth] User info stored in localStorage successfully");
      return;
    }

    // Use native secure storage for native
    await getNativeSecureStorage().setSecureValue(USER_INFO_KEY, JSON.stringify(user));
    console.log("[Auth] User info stored in native secure storage successfully");
  } catch {
    console.error("[Auth] Failed to set user info");
  }
}

export async function clearUserInfo(): Promise<void> {
  try {
    if (Platform.OS === "web") {
      // Use localStorage for web
      window.localStorage.removeItem(USER_INFO_KEY);
      return;
    }

    // Use native secure storage for native
    await getNativeSecureStorage().deleteSecureValue(USER_INFO_KEY);
  } catch {
    console.error("[Auth] Failed to clear user info");
  }
}
