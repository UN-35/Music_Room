/** @type {import('jest').Config} */
module.exports = {
  ...require("./jest.config"),
  testMatch: ["<rootDir>/test/integration/**/*.spec.ts"],
  testTimeout: 30000,
};
