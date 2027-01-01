import { LightningElement, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import isGuest from '@salesforce/user/isGuest';
import userId from '@salesforce/user/Id';
import basePath from '@salesforce/community/basePath';
import NAME from '@salesforce/schema/User.Name';
import hasCustomerAccess from '@salesforce/customPermission/VoltCare_Customer_Portal';
import hasTechnicianAccess from '@salesforce/customPermission/VoltCare_Technician_Portal';

export default class PortalUserBar extends LightningElement {
    signedIn = !isGuest;
    leaving = false;

    @wire(getRecord, { recordId: '$recordId', fields: [NAME] }) user;

    connectedCallback() {
        if (!this.signedIn) return;
        // After logout, the Back button can show a cached portal page: reload it so the
        // server checks the session again and sends the visitor to the login page.
        this.onPageShow = (event) => { if (event.persisted) window.location.reload(); };
        window.addEventListener('pageshow', this.onPageShow);
    }

    disconnectedCallback() {
        if (this.onPageShow) window.removeEventListener('pageshow', this.onPageShow);
    }

    get recordId() { return this.signedIn ? userId : undefined; }
    get homeUrl() { return `${basePath}/`; }
    get name() { return getFieldValue(this.user?.data, NAME) || 'My account'; }
    get initials() {
        return this.name.split(/\s+/).filter(Boolean).slice(0, 2).map((part) => part[0].toUpperCase()).join('');
    }
    get role() {
        if (hasCustomerAccess && hasTechnicianAccess) return 'Customer · Technician';
        if (hasTechnicianAccess) return 'Technician';
        if (hasCustomerAccess) return 'Customer';
        return 'Member';
    }
    get roleClass() { return hasTechnicianAccess && !hasCustomerAccess ? 'role tech' : 'role'; }

    logout() {
        this.leaving = true;
        // Ends the Salesforce session; Salesforce then opens the site's login page.
        window.location.assign(`${basePath.replace(/\/s$/i, '')}/secur/logout.jsp`);
    }
}
