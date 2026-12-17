@IsTest
private class PortalRoutingControllerTest {
    @IsTest static void routesByAssignedAccess() {
        User viewer = new User(
            Username='portal-router-' + System.now().getTime() + '@example.test',
            Email='router@example.test', LastName='Router', Alias='router',
            TimeZoneSidKey='Africa/Casablanca', LocaleSidKey='en_US',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US',
            ProfileId=UserInfo.getProfileId()
        );
        insert viewer;
        Map<String, Id> permissions = new Map<String, Id>();
        for (PermissionSet p : [SELECT Id, Name FROM PermissionSet WHERE Name IN ('VoltCare_Customer_Portal_Access','VoltCare_Technician_Portal_Access')]) permissions.put(p.Name, p.Id);
        System.runAs(viewer) { System.assertEquals('denied', PortalRoutingController.getDestination()); }
        PermissionSetAssignment customer = new PermissionSetAssignment(AssigneeId=viewer.Id, PermissionSetId=permissions.get('VoltCare_Customer_Portal_Access'));
        insert customer;
        System.runAs(viewer) { System.assertEquals('customer', PortalRoutingController.getDestination()); }
        insert new PermissionSetAssignment(AssigneeId=viewer.Id, PermissionSetId=permissions.get('VoltCare_Technician_Portal_Access'));
        System.runAs(viewer) { System.assertEquals('choose', PortalRoutingController.getDestination()); }
        delete customer;
        System.runAs(viewer) { System.assertEquals('technician', PortalRoutingController.getDestination()); }
    }
}
