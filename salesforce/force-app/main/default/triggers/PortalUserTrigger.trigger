trigger PortalUserTrigger on User (after insert) {
    CustomerPortalAccessAssigner.handleNewUsers(Trigger.new);
}
