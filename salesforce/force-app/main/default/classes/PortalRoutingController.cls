public with sharing class PortalRoutingController {
    @AuraEnabled(cacheable=true)
    public static String getDestination() {
        Boolean customer = false;
        Boolean technician = false;
        for (PermissionSetAssignment assignment : [
            SELECT PermissionSet.Name FROM PermissionSetAssignment
            WHERE AssigneeId = :UserInfo.getUserId()
            AND PermissionSet.Name IN ('VoltCare_Customer_Portal_Access', 'VoltCare_Technician_Portal_Access')
        ]) {
            customer = customer || assignment.PermissionSet.Name == 'VoltCare_Customer_Portal_Access';
            technician = technician || assignment.PermissionSet.Name == 'VoltCare_Technician_Portal_Access';
        }
        return customer && technician ? 'choose' : customer ? 'customer' : technician ? 'technician' : 'denied';
    }
}
