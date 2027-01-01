@IsTest
private class PortalLoginControllerTest {
    @IsTest
    static void blankCredentialsAreRefused() {
        try {
            PortalLoginController.login(' ', 'secret', null);
            Assert.fail('A blank username must be refused');
        } catch (AuraHandledException e) {
            Assert.areEqual('Enter your username and password.', e.getMessage());
        }
    }

    @IsTest
    static void failedLoginGivesOneGenericMessage() {
        // Outside a site Site.login returns no page, like a wrong password does.
        try {
            PortalLoginController.login('nobody@example.com', 'wrong', '/technicians/');
            Assert.fail('A failed login must raise an error');
        } catch (AuraHandledException e) {
            Assert.areEqual(PortalLoginController.FAILED, e.getMessage());
        }
    }

    @IsTest
    static void startUrlStaysInsideTheSite() {
        Assert.areEqual('/technicians/', PortalLoginController.safeStartUrl('/technicians/'));
        Assert.isNull(PortalLoginController.safeStartUrl('https://evil.example.com'));
        Assert.isNull(PortalLoginController.safeStartUrl('//evil.example.com'));
        Assert.isNull(PortalLoginController.safeStartUrl('/\\evil.example.com'));
        Assert.isNull(PortalLoginController.safeStartUrl(null));
    }
}
