/**
 * Signs a portal user in from the VoltCare login page.
 * Runs as the site guest user, so it only wraps Site.login: Salesforce checks the password,
 * creates the session and returns the URL that opens the portal with it.
 */
public without sharing class PortalLoginController {
    @TestVisible private static final String FAILED = 'Wrong username or password.';

    @AuraEnabled
    public static String login(String username, String password, String startUrl) {
        if (String.isBlank(username) || String.isBlank(password)) {
            throw error('Enter your username and password.');
        }
        PageReference portal;
        try {
            portal = Site.login(username.trim(), password, safeStartUrl(startUrl));
        } catch (Exception e) {
            portal = null;
        }
        if (portal == null) {
            throw error(FAILED);
        }
        return portal.getUrl();
    }

    // Only paths inside this site: never send a user to another domain after login.
    @TestVisible
    private static String safeStartUrl(String startUrl) {
        if (String.isBlank(startUrl) || !startUrl.startsWith('/') || startUrl.startsWith('//') || startUrl.contains('\\')) {
            return null;
        }
        return startUrl;
    }

    private static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}
