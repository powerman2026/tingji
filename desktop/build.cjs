const fs = require("fs");
const { code } = require("@vue/compiler-dom").compile(
  fs.readFileSync("view.html", "utf8"),
  { mode: "module", prefixIdentifiers: true, hoistStatic: true },
);
require("esbuild").buildSync({
  stdin: {
    contents: code + "\n" + fs.readFileSync("view.js", "utf8"),
    resolveDir: process.cwd(),
  },
  outfile: "ui/app.js",
  minify: true,
  bundle: true,
  define: {
    "process.env.NODE_ENV": '"production"',
    __VUE_OPTIONS_API__: "false",
    __VUE_PROD_DEVTOOLS__: "false",
    __VUE_PROD_HYDRATION_MISMATCH_DETAILS__: "false",
  },
});
