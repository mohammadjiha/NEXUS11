// NEXUS Cloud Functions.
//
// Each feature lives in its own file next to this one; this file only gathers
// their exports for the Firebase CLI. shared.js initialises Firebase and holds
// the helpers more than one feature uses.

require("./shared");

Object.assign(
  exports,
  require("./commission"),
  require("./shop"),
  require("./accounts"),
  require("./notifications"),
  require("./push_registration"),
  require("./trophies"),
  require("./ai"),
  require("./broadcasts"),
  require("./login_security"),
  require("./email_login"),
  require("./account_notice"),
  require("./password_reset"),
  require("./meal_vendors"),
  require("./reminders"),
  require("./adaptive_coaching"),
  require("./club360"),
  require("./spotter"),
  require("./support"),
  require("./meal_orders"),
  require("./super_admin"),
  require("./device_lock"),
  require("./library"),
  require("./buddy"),
  require("./trial"),
  require("./oversight"),
  require("./attendance"),
  require("./backups"),
);
