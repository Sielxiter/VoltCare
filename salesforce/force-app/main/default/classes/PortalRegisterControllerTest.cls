@IsTest
private class PortalRegisterControllerTest {
    @IsTest
    static void missingOrBadFieldsAreRefused() {
        Assert.areEqual('Enter your first and last name.', PortalRegisterController.validate('', 'Doe', 'a@b.co', 'password1'));
        Assert.areEqual('Your name is too long.', PortalRegisterController.validate('A'.repeat(41), 'Doe', 'a@b.co', 'password1'));
        Assert.areEqual('Enter a valid email address.', PortalRegisterController.validate('Sara', 'Doe', 'not-an-email', 'password1'));
        Assert.areEqual('Your password needs at least 8 characters.', PortalRegisterController.validate('Sara', 'Doe', 'sara@example.com', 'short'));
        Assert.isNull(PortalRegisterController.validate('Sara', 'Doe', 'sara@example.com', 'password1'));
    }

    @IsTest
    static void registerShowsTheValidationMessage() {
        try {
            PortalRegisterController.register('Sara', 'Doe', 'nope', 'password1', null);
            Assert.fail('A bad email must be refused');
        } catch (AuraHandledException e) {
            Assert.areEqual('Enter a valid email address.', e.getMessage());
        }
    }

    @IsTest
    static void anExistingUsernameIsRefused() {
        String username = UserInfo.getUserName();
        Assert.isTrue(PortalRegisterController.usernameTaken(username));
        try {
            PortalRegisterController.register('Sara', 'Doe', username, 'password1', null);
            Assert.fail('An existing username must be refused');
        } catch (AuraHandledException e) {
            Assert.areEqual(PortalRegisterController.TAKEN, e.getMessage());
        }
    }

    @IsTest
    static void aFailedSignUpLeavesNoAccountBehind() {
        // Outside a site Salesforce cannot create the portal user, like any other failure.
        try {
            PortalRegisterController.register('Sara', 'Doe', 'sara.' + Crypto.getRandomInteger() + '@example.com', 'password1', null);
            Assert.fail('Sign-up cannot succeed outside a site');
        } catch (AuraHandledException e) {
            Assert.isFalse(String.isBlank(e.getMessage()));
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Account WHERE Name = 'Sara Doe']);
    }

    @IsTest
    static void customerAccountAndUserAreBuiltForThePortal() {
        Account account = PortalRegisterController.newCustomerAccount('Sara', 'Doe');
        Assert.areEqual('Sara Doe', account.Name);

        User user = PortalRegisterController.newUser('Sara', 'Doe', 'sara@example.com');
        Assert.areEqual('sara@example.com', user.Username);
        Assert.areEqual('sara@example.com', user.Email);
        Assert.isTrue(user.CommunityNickname.startsWith('SaraDoe'));
        Assert.isTrue(user.CommunityNickname.length() <= 40);
    }

    @IsTest
    static void selfRegisteredContactsBecomeCustomers() {
        Test.startTest();
        System.enqueueJob(new PortalRegisterController.MarkAsCustomer('nobody.' + Crypto.getRandomInteger() + '@example.com'));
        Test.stopTest();
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Contact_Type__c = 'Customer' AND Email LIKE 'nobody.%']);
    }
}
