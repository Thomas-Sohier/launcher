// What the models of a modal implement, apart from the slot that holds them.

/// State of a modal drawn above the home or Guide surface. While one is up it
/// owns the input; the shell routes keys to it by its type.
abstract interface class LauncherModal {}
