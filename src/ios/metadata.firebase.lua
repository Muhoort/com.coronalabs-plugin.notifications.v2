local metadata =
{
	plugin =
	{
		format = 'staticLibrary',
		-- c++: FirebaseAnalytics, GoogleAppMeasurement and
		-- GoogleAdsOnDeviceConversion link it (their module.modulemap)
		staticLibs = { "z", "sqlite3", "c++", "NotificationsV2Plugin.firebase" },
		-- Muhoort (T106): FirebaseAnalytics 13.2.0 (FIRAnalytics, used by
		-- plugin.muhoortauth's logEvent) and GoogleAdsOnDeviceConversion 3.8.0
		-- (Google Ads' on-device conversion measurement), both from Firebase's
		-- 13.2.0 Firebase.zip; GoogleAppMeasurementIdentitySupport removed so
		-- nothing reads the advertising ID (no tracking prompt)
		frameworks = {'FBLPromises', 'FirebaseCore', 'FirebaseCoreInternal', 'FirebaseInstallations', 'FirebaseMessaging', 'FirebaseAnalytics', 'GoogleAppMeasurement', 'GoogleAdsOnDeviceConversion', 'nanopb', "GoogleDataTransport" ,"GoogleUtilities", "CoreTelephony" },
		frameworksOptional = { 'UserNotifications', 'UserNotificationsUI' },
		delegates = { 'CoronaNotificationsDelegate' },
		usesSwift =true,
	}
}

return metadata
