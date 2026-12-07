/// Compile-time switch for the whole Semble feature. In its own file so the
/// feature's services can read it without importing the public interface.
const bool sembleEnabled = bool.fromEnvironment('SEMBLE', defaultValue: true);
