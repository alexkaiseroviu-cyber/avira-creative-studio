module.exports = {
  dependency: {
    platforms: {
      ios: { podspecPath: "./ios/AVIRAMediaCore.podspec" },
      android: {
        sourceDir: "./android",
        packageImportPath: "import com.avira.mediacore.AVIRAMediaCorePackage;",
        packageInstance: "new AVIRAMediaCorePackage()",
      },
    },
  },
};
