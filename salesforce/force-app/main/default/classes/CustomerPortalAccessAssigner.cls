/**
 * Gives new portal users the customer permission set, so a customer who signs up
 * on the site can use the portal at once. Technicians (Contact Type = Technician)
 * are skipped: an admin gives them the technician permission set by hand.
 */
public without sharing class CustomerPortalAccessAssigner {
    public static final String PERMISSION_SET = 'VoltCare_Customer_Portal_Access';

    public static void handleNewUsers(List<User> users) {
        Set<Id> portalUserIds = new Set<Id>();
        for (User item : users) {
            if (item.ContactId != null) {
                portalUserIds.add(item.Id);
            }
        }
        // Self-registration creates the Contact in the same transaction, so the
        // permission set assignment (a setup object) is done in its own transaction.
        if (!portalUserIds.isEmpty() && !System.isFuture() && !System.isBatch()) {
            assignLater(portalUserIds);
        }
    }

    @future
    private static void assignLater(Set<Id> userIds) {
        assign(userIds);
    }

    @TestVisible
    private static void assign(Set<Id> userIds) {
        List<PermissionSet> permissionSets = [
            SELECT Id FROM PermissionSet WHERE Name = :PERMISSION_SET WITH SYSTEM_MODE LIMIT 1
        ];
        if (permissionSets.isEmpty()) {
            return;
        }
        Id permissionSetId = permissionSets[0].Id;

        Set<Id> alreadyAssigned = new Set<Id>();
        for (PermissionSetAssignment assignment : [
            SELECT AssigneeId FROM PermissionSetAssignment
            WHERE PermissionSetId = :permissionSetId AND AssigneeId IN :userIds
            WITH SYSTEM_MODE
        ]) {
            alreadyAssigned.add(assignment.AssigneeId);
        }

        List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
        for (User item : [
            SELECT Id, Contact.Contact_Type__c FROM User
            WHERE Id IN :userIds AND IsActive = true AND ContactId != null
            WITH SYSTEM_MODE
        ]) {
            if (item.Contact.Contact_Type__c != 'Technician' && !alreadyAssigned.contains(item.Id)) {
                assignments.add(new PermissionSetAssignment(AssigneeId = item.Id, PermissionSetId = permissionSetId));
            }
        }
        if (!assignments.isEmpty()) {
            insert as system assignments;
        }
    }
}
