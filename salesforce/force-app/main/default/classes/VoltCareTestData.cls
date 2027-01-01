/**
 * Test data for portal tests. Creates real Experience Cloud users inside the test,
 * so tests do not depend on records that happen to exist in the org.
 */
@IsTest
public class VoltCareTestData {
    public static final String CUSTOMER_PERMISSION_SET = 'VoltCare_Customer_Portal_Access';
    public static final String TECHNICIAN_PERMISSION_SET = 'VoltCare_Technician_Portal_Access';
    private static final String PORTAL_PROFILE = 'Customer Community Login User';
    private static User accountOwner;
    private static Integer counter = 0;

    /** A unique suffix: external IDs and usernames are unique across the whole org. */
    public static String uniqueKey() {
        counter++;
        return String.valueOf(Crypto.getRandomInteger() & 2147483647) + counter;
    }

    /** A portal user with its Account and Contact, holding the given permission set. */
    public static User portalUser(String contactType, String permissionSetName) {
        User user = newPortalUser(contactType);
        // Users and permission sets are setup objects: runAs keeps their inserts
        // apart from the test's own records (Stations, Cases), avoiding MIXED_DML_OPERATION.
        System.runAs(currentUser()) {
            insert as system user;
            if (permissionSetName != null) {
                insert as system new PermissionSetAssignment(
                    AssigneeId = user.Id,
                    PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :permissionSetName].Id
                );
            }
        }
        return [SELECT Id, ContactId, Contact.AccountId FROM User WHERE Id = :user.Id];
    }

    public static User customer() {
        return portalUser('Customer', CUSTOMER_PERMISSION_SET);
    }

    public static User technician() {
        return portalUser('Technician', TECHNICIAN_PERMISSION_SET);
    }

    /** An unsaved portal user whose Account and Contact already exist. */
    public static User newPortalUser(String contactType) {
        String key = uniqueKey();
        Contact contact;
        // A portal Account must be owned by a user with a role. runAs keeps the
        // Account and Contact inserts apart from the setup-object inserts.
        System.runAs(owner()) {
            Account account = new Account(Name = 'VoltCare test account ' + key, OwnerId = owner().Id);
            insert as system account;
            contact = new Contact(
                LastName = 'Test ' + key,
                AccountId = account.Id,
                External_Id__c = 'TEST-' + key,
                Contact_Type__c = contactType
            );
            insert as system contact;
        }
        return new User(
            ContactId = contact.Id,
            ProfileId = [SELECT Id FROM Profile WHERE Name = :PORTAL_PROFILE].Id,
            LastName = 'Test ' + key,
            Email = 'portal' + key + '@voltcare-test.example',
            Username = 'portal' + key + '@voltcare-test.example',
            Alias = 'vt' + key.right(6),
            TimeZoneSidKey = 'Europe/Paris',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US'
        );
    }

    public static Borne__c chargingPoint(String status) {
        String key = uniqueKey();
        Station__c station = new Station__c(Name = 'Test station ' + key, External_Id__c = 'TEST-STATION-' + key);
        insert as system station;
        Borne__c borne = new Borne__c(
            Name = 'Test point ' + key,
            External_Id__c = 'TEST-BORNE-' + key,
            Station__c = station.Id,
            Status__c = status
        );
        insert as system borne;
        return borne;
    }

    private static User owner() {
        if (accountOwner == null) {
            String key = uniqueKey();
            accountOwner = new User(
                ProfileId = UserInfo.getProfileId(),
                LastName = 'Owner ' + key,
                Email = 'owner' + key + '@voltcare-test.example',
                Username = 'owner' + key + '@voltcare-test.example',
                Alias = 'vo' + key.right(6),
                TimeZoneSidKey = 'Europe/Paris',
                LocaleSidKey = 'en_US',
                EmailEncodingKey = 'UTF-8',
                LanguageLocaleKey = 'en_US'
            );
            System.runAs(currentUser()) {
                UserRole role = new UserRole(Name = 'VoltCare test owner role');
                insert as system role;
                accountOwner.UserRoleId = role.Id;
                insert as system accountOwner;
            }
        }
        return accountOwner;
    }

    private static User currentUser() {
        return new User(Id = UserInfo.getUserId());
    }
}
