module.exports = {
  dependency: {
    platforms: {
      android: {
        sourceDir: "./android",
        packageImportPath: "import com.avira.mediacore.AVIRAMediaCorePackage;",
        packageInstance: "new AVIRAMediaCorePackage()",
      },
    },
  },
};
