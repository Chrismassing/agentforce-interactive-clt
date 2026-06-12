import { LightningElement, api, track } from 'lwc';

/**
 * upmAccountMultiSelect
 *
 * Renderer LWC for the UPM Account Selector Custom Lightning Type. The whole
 * UpmAccountSearchResult instance ({ accountIds, accountNames, searchString })
 * is passed in via the implicit `value` attribute (lists/primitive-bearing
 * types must use implicit mapping — explicit {!$attrs.*} mapping is rejected
 * by the renderer). It renders an SLDS checkbox list, tracks the user's
 * selection, and dispatches a `valuechange` CustomEvent carrying the selected
 * IDs when the user clicks "Confirm Selection".
 *
 * Constraints honored for the Agentforce output surface:
 *   - Only @api / @track and standard DOM events. No @wire, no Apex imports.
 *   - SLDS utility classes only; no external CSS dependency.
 */
export default class UpmAccountMultiSelect extends LightningElement {
    // Implicit mapping: the entire custom Lightning type instance arrives here.
    @api value;

    // Convenience getters so the rest of the component reads cleanly. They also
    // tolerate the type instance being provided directly as @api props (e.g. in
    // a Jest harness or a future explicit-mapping surface).
    @api accountIds;
    @api accountNames;
    @api searchString;

    get _accountIds() {
        const v = this.value && this.value.accountIds;
        return Array.isArray(v) ? v : (Array.isArray(this.accountIds) ? this.accountIds : []);
    }

    get _accountNames() {
        const v = this.value && this.value.accountNames;
        return Array.isArray(v) ? v : (Array.isArray(this.accountNames) ? this.accountNames : []);
    }

    get _searchString() {
        return (this.value && this.value.searchString) || this.searchString;
    }

    // Set of selected account IDs. Tracked so the template re-renders the
    // confirm button's disabled state and the selection count.
    @track _selectedIds = new Set();
    @track confirmed = false;

    /**
     * Build one display row per account from the parallel arrays. Guards
     * against mismatched / null inputs so a bad payload renders empty rather
     * than throwing inside the agent panel.
     */
    get accounts() {
        const ids = this._accountIds;
        const names = this._accountNames;
        const rows = [];
        for (let i = 0; i < ids.length; i++) {
            const id = ids[i];
            rows.push({
                id,
                name: names[i] !== undefined ? names[i] : id,
                checked: this._selectedIds.has(id)
            });
        }
        return rows;
    }

    get hasAccounts() {
        return this.accounts.length > 0;
    }

    get selectedCount() {
        return this._selectedIds.size;
    }

    get confirmDisabled() {
        return this._selectedIds.size === 0 || this.confirmed;
    }

    get headerText() {
        const term = this._searchString ? ` for "${this._searchString}"` : '';
        return `Accounts${term} (${this.accounts.length})`;
    }

    handleCheckboxChange(event) {
        const id = event.target.dataset.id;
        if (!id) {
            return;
        }
        if (event.target.checked) {
            this._selectedIds.add(id);
        } else {
            this._selectedIds.delete(id);
        }
        // Reassign to trigger reactivity on the tracked Set.
        this._selectedIds = new Set(this._selectedIds);
    }

    handleConfirm() {
        const selectedIds = Array.from(this._selectedIds);
        if (selectedIds.length === 0) {
            // eslint-disable-next-line no-console
            console.error('upmAccountMultiSelect: confirm clicked with no selection.');
            return;
        }
        this.confirmed = true;
        this.dispatchEvent(
            new CustomEvent('valuechange', {
                detail: { selectedIds },
                bubbles: true,
                composed: true
            })
        );
    }
}
