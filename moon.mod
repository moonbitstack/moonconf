name = "moonbitstack/moonconf"

version = "0.3.0"

readme = "README.md"

repository = "https://github.com/moonbitstack/moonconf"

license = "Apache-2.0"

keywords = [
  "config",
  "configuration",
  "ini",
  "properties",
  "java-properties",
  "dotenv",
  "env",
  "hocon",
  "hcl",
  "variable-expansion",
  "interpolation",
  "layering",
  "binding",
  "settings",
  "figment",
  "viper",
  "dotenv",
]

description = "Configuration files, their expansion, their layering and their binding to a typed model."

source = "src"

import {
  "moonbitstack/moonmodel@0.2.6",
  "moonbitstack/moonyaml@0.2.4",
  "moonbitstack/moontoml@0.2.5",
  "moonbitstack/moonjson@0.5.5",
  "moonbitstack/moonknob@0.3.1",
}
