/**
 * Creates a customer account from the VoltCare sign-up page and signs the customer in.
 * Runs as the site guest user. Each customer gets an Account of their own; Salesforce
 * creates the Contact and the portal user, and PortalUserTrigger gives customer access.
 */
public without sharing class PortalRegisterController {
    @TestVisible private static final String FAILED = 'We could not create your account. Please try again later.';
    @TestVisible private static final String TAKEN = 'An account with this email already exists. Sign in instead.';
    private static final String EMAIL_FORMAT = '^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$';

    @AuraEnabled
    public static String register(String firstName, String lastName, String email, String password, String startUrl) {
        String problem = validate(firstName, lastName, email, password);
        if (problem != null) {
            throw error(problem);
        }
        String username = email.trim().toLowerCase();
        if (usernameTaken(username)) {
            throw error(TAKEN);
        }

        Savepoint beforeSignUp = Database.setSavepoint();
        try {
            Account account = newCustomerAccount(firstName.trim(), lastName.trim());
            insert as system account;
            Id userId = Site.createExternalUser(newUser(firstName.trim(), lastName.trim(), username), account.Id, password);
            if (userId == null) {
                throw new SignUpException('No portal user was created');
            }
            // The new user cannot share a transaction with a Contact update: do it right after.
            System.enqueueJob(new MarkAsCustomer(username));
        } catch (Site.ExternalUserCreateException e) {
            Database.rollback(beforeSignUp);
            // These messages come from Salesforce (password policy, duplicate username) and are safe to show.
            throw error(String.join(e.getDisplayMessages(), ' '));
        } catch (Exception e) {
            Database.rollback(beforeSignUp);
            throw error(FAILED);
        }

        PageReference portal = Site.login(username, password, PortalLoginController.safeStartUrl(startUrl));
        return portal == null ? null : portal.getUrl();
    }

    @TestVisible
    private static String validate(String firstName, String lastName, String email, String password) {
        if (String.isBlank(firstName) || String.isBlank(lastName)) {
            return 'Enter your first and last name.';
        }
        if (firstName.trim().length() > 40 || lastName.trim().length() > 80) {
            return 'Your name is too long.';
        }
        if (String.isBlank(email) || !System.Pattern.matches(EMAIL_FORMAT, email.trim())) {
            return 'Enter a valid email address.';
        }
        if (String.isBlank(password) || password.length() < 8) {
            return 'Your password needs at least 8 characters.';
        }
        return null;
    }

    @TestVisible
    private static Boolean usernameTaken(String username) {
        return ![SELECT Id FROM User WHERE Username = :username WITH SYSTEM_MODE LIMIT 1].isEmpty();
    }

    // A portal account's owner must have a role: use an active administrator who has one.
    @TestVisible
    private static Account newCustomerAccount(String firstName, String lastName) {
        Account account = new Account(Name = firstName + ' ' + lastName);
        for (User owner : [
            SELECT Id, Profile.Name FROM User
            WHERE IsActive = true AND UserRoleId != null AND UserType = 'Standard'
            WITH SYSTEM_MODE
            ORDER BY CreatedDate
            LIMIT 50
        ]) {
            if (account.OwnerId == null || owner.Profile.Name == 'System Administrator') {
                account.OwnerId = owner.Id;
            }
            if (owner.Profile.Name == 'System Administrator') {
                break;
            }
        }
        return account;
    }

    @TestVisible
    private static User newUser(String firstName, String lastName, String username) {
        String nickname = (firstName + lastName).replaceAll('[^A-Za-z0-9]', '').left(28)
            + String.valueOf(Crypto.getRandomInteger()).replace('-', '').left(8);
        return new User(
            Username = username,
            Email = username,
            FirstName = firstName,
            LastName = lastName,
            CommunityNickname = nickname
        );
    }

    private class SignUpException extends Exception {}

    public class MarkAsCustomer implements Queueable {
        private final String username;
        public MarkAsCustomer(String username) { this.username = username; }

        public void execute(QueueableContext context) {
            List<Contact> contacts = new List<Contact>();
            for (User item : [
                SELECT ContactId FROM User
                WHERE Username = :username AND ContactId != null AND Contact.Contact_Type__c = null
                WITH SYSTEM_MODE
            ]) {
                contacts.add(new Contact(Id = item.ContactId, Contact_Type__c = 'Customer'));
            }
            if (!contacts.isEmpty()) {
                update as system contacts;
            }
        }
    }

    private static AuraHandledException error(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}
