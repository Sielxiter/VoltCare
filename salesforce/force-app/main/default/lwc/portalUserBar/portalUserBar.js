import { LightningElement, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import isGuest from '@salesforce/user/isGuest';
import userId from '@salesforce/user/Id';
import basePath from '@salesforce/community/basePath';
import NAME from '@salesforce/schema/User.Name';
import hasCustomerAccess from '@salesforce/customPermission/VoltCare_Customer_Portal';
import hasTechnicianAccess from '@salesforce/customPermission/VoltCare_Technician_Portal';

// Page-level layout fixes. This bar sits in the theme header of every page, so it is the one
// place that can reach outside the components: full-width sections and a sticky header.
const PAGE_STYLE_ID = 'voltcare-page-style';
const PAGE_STYLE = `
html { background: #f4f7fa; }
body { margin: 0; }
webruntime-router-container { display: block; }
community_layout-section.comm-section-container { padding: 0 !important; }
community_layout-section .columns-content { max-width: none !important; padding: 0 !important; gap: 0 !important; }
community_layout-column { padding: 0 !important; }
community_builder-seo-assistant.component-wrapper-spacer { margin: 0 !important; }
community_byo-scoped-header-and-footer > header { position: sticky; top: 0; z-index: 100; }
`;

function applyPageStyle() {
    if (document.getElementById(PAGE_STYLE_ID)) return;
    const style = document.createElement('style');
    style.id = PAGE_STYLE_ID;
    style.textContent = PAGE_STYLE;
    document.head.appendChild(style);
}

export default class PortalUserBar extends LightningElement {
    signedIn = !isGuest;
    leaving = false;

    @wire(getRecord, { recordId: '$recordId', fields: [NAME] }) user;

    connectedCallback() {
        applyPageStyle();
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
