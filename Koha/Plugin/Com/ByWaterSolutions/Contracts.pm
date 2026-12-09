package Koha::Plugin::Com::ByWaterSolutions::Contracts;

use Modern::Perl;

use C4::Installer qw(TableExists);
use C4::Context qw(userenv);
use Koha::Patrons;

use JSON qw(decode_json);
use List::MoreUtils qw( any );

use base qw(Koha::Plugins::Base);

## Here we set our plugin version
our $VERSION         = "{VERSION}";
our $MINIMUM_VERSION = "22.11.00";

## Here is our metadata, some keys are required, some are optional
our $metadata = {
    name            => 'Contracts Plugin',
    author          => 'Nick Clemens',
    date_authored   => '2022-06-29',
    date_updated    => "1900-01-01",
    minimum_version => $MINIMUM_VERSION,
    maximum_version => undef,
    version         => $VERSION,
    description =>
      'This plugin adds the ability to manage contract permissions in Koha.',
};

use Module::Metadata;
use Koha::Database;
use Koha::Schema;
BEGIN {
    my $path = Module::Metadata->find_module_by_name(__PACKAGE__);
    $path =~ s!\.pm$!/lib!;
    unshift @INC, $path;

    require Koha::Schema::Result::KohaPluginComBywatersolutionsContractsContract;
    require Koha::Schema::Result::KohaPluginComBywatersolutionsContractsPermission;
    require Koha::Schema::Result::KohaPluginComBywatersolutionsContractsResource;
    require Koha::Contracts;
    require Koha::ContractPermissions;
    require Koha::ContractResources;


    # register the additional schema classes
    Koha::Schema->register_class(KohaPluginComBywatersolutionsContractsContract => 'Koha::Schema::Result::KohaPluginComBywatersolutionsContractsContract');
    Koha::Schema->register_class(KohaPluginComBywatersolutionsContractsPermission => 'Koha::Schema::Result::KohaPluginComBywatersolutionsContractsPermission');
    Koha::Schema->register_class(KohaPluginComBywatersolutionsContractsResource => 'Koha::Schema::Result::KohaPluginComBywatersolutionsContractsResource');
    # Register them in the schema in use too, instead of replacing it with
    # Koha::Database->schema({ new => 1 }): the plugin can be compiled again
    # while it is in use (e.g. when Koha installs or upgrades plugins), and the
    # transaction in progress, if any, would be lost, its locks blocking the
    # new connection
    my $schema = Koha::Database->schema;
    for my $moniker (
        qw(
            KohaPluginComBywatersolutionsContractsContract
            KohaPluginComBywatersolutionsContractsPermission
            KohaPluginComBywatersolutionsContractsResource
        )
        )
    {
        $schema->register_source( $moniker => Koha::Schema->source($moniker) )
            unless grep { $_ eq $moniker } $schema->sources;
    }
}


sub new {
    my ( $class, $args ) = @_;

    ## We need to add our metadata here so our base class can access it
    $args->{'metadata'} = $metadata;
    $args->{'metadata'}->{'class'} = $class;

    ## Here, we call the 'new' method for our base class
    ## This runs some additional magic and checking
    ## and returns our actual $self
    my $self = $class->SUPER::new($args);

    return $self;
}

sub install {
    my ( $self, $args ) = @_;
    my $dbh = C4::Context->dbh;

    my $contracts_table = $self->get_qualified_table_name('contracts');
    unless( TableExists( $contracts_table ) ){
        $dbh->do( "
            CREATE TABLE `$contracts_table` (
                contract_id INT(10) NOT NULL AUTO_INCREMENT,
                supplier_id INT(10) NULL,
                contract_number VARCHAR(255),
                created_on timestamp NOT NULL DEFAULT current_timestamp(),
                created_user INT(11) NOT NULL,
                updated_on timestamp NOT NULL DEFAULT current_timestamp() ON UPDATE current_timestamp(),
                updated_user INT(11) NOT NULL,
                rvn VARCHAR(255),
                users VARCHAR(255),
                PRIMARY KEY (`contract_id`),
                CONSTRAINT `contracts_plugin_contracts_ibfk_1` FOREIGN KEY (`supplier_id`) REFERENCES `aqbooksellers` (`id`)
            ) ENGINE = INNODB;
        " );
    }
    my $permissions_table = $self->get_qualified_table_name('permissions');
    unless( TableExists( $permissions_table ) ){
        $dbh->do( "
            CREATE TABLE $permissions_table (
                permission_id INT(10) NOT NULL AUTO_INCREMENT,
                contract_id INT( 10 ) NULL,
                permission_type VARCHAR(255) NOT NULL,
                permission_code VARCHAR(255) NOT NULL,
                permission_date datetime NOT NULL DEFAULT current_timestamp(),
                form_signed TINYINT(1),
                note longtext COLLATE utf8mb4_unicode_ci,
                PRIMARY KEY (`permission_id`),
                CONSTRAINT `contracts_plugin_permissions_ibfk_1` FOREIGN KEY (`contract_id`) REFERENCES `$contracts_table` (`contract_id`)
            ) ENGINE = INNODB;
        " );
    }
    my $resources_table = $self->get_qualified_table_name('resources');
    unless( TableExists( $resources_table ) ){
        $dbh->do( "
            CREATE TABLE $resources_table (
                resource_id INT(10) NOT NULL AUTO_INCREMENT,
                permission_id INT( 10 ) NULL,
                biblionumber INT(10) NOT NULL,
                PRIMARY KEY (`resource_id`),
                CONSTRAINT `contracts_plugin_resources_ibfk_1` FOREIGN KEY (`permission_id`) REFERENCES `$permissions_table` (`permission_id`)
            ) ENGINE = INNODB;
        " );

    }

    $dbh->do("INSERT IGNORE INTO authorised_value_categories( category_name, is_system ) VALUES ('PERMISSION_TYPES', NULL)");
    $dbh->do("INSERT IGNORE INTO authorised_values( category, lib, authorised_value ) VALUES ('PERMISSION_TYPES','Public Domain, No Notice','A1 B1a C1 D1 E1 F1 G1 H1 I1 J1 K1')");
    $dbh->do("INSERT IGNORE INTO authorised_values( category, lib, authorised_value ) VALUES ('PERMISSION_TYPES','Permission Granted','A1 B1a C1 D2 E1 F1 G2 H2 I1 J1 K3')");
    $dbh->do("INSERT IGNORE INTO authorised_values( category, lib, authorised_value ) VALUES ('PERMISSION_TYPES','Permission Denied','A1 B8a C1 D2 E1 F2a F2b G2 H2 I1 J9 P1 P4 P13 P15')");
    $dbh->do("INSERT IGNORE INTO authorised_values( category, lib, authorised_value ) VALUES ('PERMISSION_TYPES','Contract Conditions','A1 B4b C1 D2 E1 F9 G1 H2 I1 J1 K2j')");
    $dbh->do("INSERT IGNORE INTO authorised_values( category, lib, authorised_value ) VALUES ('PERMISSION_TYPES','Protected','A1 B4b C1 D2 E1 F9 G2 H2 I1 J1 K2j')");
    $dbh->do("INSERT IGNORE INTO authorised_values( category, lib, authorised_value ) VALUES ('PERMISSION_TYPES','Public Domain','A1 B1a C1 D1 E1 F1 G1 H1 I1 J1 K1')");
    $dbh->do("INSERT IGNORE INTO authorised_values( category, lib, authorised_value ) VALUES ('PERMISSION_TYPES','Limited Permission Granted','A1 B1a C1 D2 E1 F1 G2 H2 I1 J1 K3a M3a N4a')");

    return 1;
}

sub configure {
    my ( $self, $args ) = @_;
    my $cgi = $self->{'cgi'};

    my $userenv = C4::Context->userenv;
    my $logged_in_user = Koha::Patrons->find( $userenv->{number} );
    my $template = $self->get_template({ file => 'config.tt' });
    if( $logged_in_user->is_superlibrarian ){
        if( $cgi->param('save') ){
            my $auth_users = $cgi->param('authorized_users');
            $self->store_data({
                authorized_users => $auth_users
            });
            $self->go_home();
        }
        else {
            my $auth_users = $self->retrieve_data('authorized_users');
            $template->param( authorized_users => $auth_users );
        }
    } else {
            $template->param( not_authorized => 1 );
    }
    print $cgi->header();
    print $template->output();
}

sub tool {
    my ( $self, $args ) = @_;
    my $cgi = $self->{'cgi'};

    $self->tool_step_1();
}

sub tool_step_1 {
    my ( $self, $args ) = @_;
    my $cgi = $self->{'cgi'};
    my $userenv = C4::Context->userenv;

    my $biblionumber = $cgi->param('biblionumber');
    my $template = $self->get_template({ file => 'contracts.tt' });
    $template->param( can_manage_contracts => 1 ) if $self->is_user_authorized({ borrowernumber => $userenv->{number} });
    my $count = Koha::Contracts->search()->count;
    $template->param( contracts_count => $count );
    $template->param( biblionumber => $biblionumber ) if $biblionumber;
    print $cgi->header();
    print $template->output();
}

sub is_user_authorized {
    my ( $self, $params ) = @_;
    my $borrowernumber = $params->{borrowernumber};

    my $auth_users = $self->retrieve_data('authorized_users');

    return any { $_ eq $borrowernumber } split(',',$auth_users);
}



sub upgrade {
    my ( $self, $args ) = @_;

    my $dbh = C4::Context->dbh;
    my $contracts_table = $self->get_qualified_table_name('contracts');

    try {
        $dbh->do("ALTER TABLE $contracts_table ADD rvn VARCHAR(255) AFTER updated_user");
        $dbh->do("ALTER TABLE $contracts_table ADD users VARCHAR(255) AFTER rvn");
    } catch {
        warn "ERROR DURING UPGRADE: $_";
    }

    return 1;
}

sub uninstall() {
    my ( $self, $args ) = @_;

    return 1;
}

sub intranet_head {
    my ( $self ) =@_;

    return q|
        <style>
            #contract_modal_results {
                display: flex;
                flex-direction: column;
            }
            #contract_results {
                font-weight: 700;
                padding-left: 1em;
            }
            .contract_result_bottom {
                border-bottom: 1px solid #000;
            }
            .contract_result_bottom td {
                padding-bottom: 10px;
            }
        </style>
        <div id="contract_modal" class="modal" tabindex="-1" role="dialog" aria-hidden="true">
            <div class="modal-dialog modal-lg">
                <div class="modal-content">
                    <div class="modal-header">
                        <h1 class="modal-title">Contract Info</h1>
                        <button type="button" class="closebtn" data-bs-dismiss="modal" aria-label="Close">x</button>
                    </div>
                    <div class="modal-body">
                        <table id="contract_modal_results" class="table">
                        </table>
                    </div>
                    <div class="modal-footer">
                        <button type="button" class="btn btn-secondary" data-bs-dismiss="modal">Close</button>
                    </div>
                </div>
            </div>
        </div>
        <div id="components_modal" class="modal" tabindex="-1" role="dialog" aria-hidden="true">
            <div class="modal-dialog modal-lg">
                <div class="modal-content">
                    <div class="modal-header">
                        <h1 class="modal-title">Components Info</h1>
                        <button type="button" class="closebtn" data-bs-dismiss="modal" aria-label="Close">x</button>
                    </div>
                    <div class="modal-body">
                    <div>
                        <a href="#" class="btn btn-link" id="select_all_plugin"><i class="fa fa-check"></i> Select all</a>
                        <a href="#" class="btn btn-link" id="clear_all_plugin"><i class="fa fa-check"></i> Clear all</a>
                        <a href="#" class="btn btn-link" id="select_all_linked"><i class="fa fa-check"></i> Select all LINKED</a>
                        <a href="#" class="btn btn-link" id="select_all_unlinked"><i class="fa fa-check"></i> Select all UNLINKED</a>
                    </div>
                    <table id="component_modal_results" class="table">
                        <thead>
                            <tr>
                                <th></th>
                                <th>Related Biblio</th>
                                <th>Related Title</th>
                                <th>Relationship Type</th>
                                <th>Linked to Contract</th>
                            <tr>
                        </thead>
                        <tbody>
                        </tbody>
                    </table>
                    </div>
                    <div class="modal-footer">
                        <button class="linktocontract" type="button" class="btn btn-primary">Link to contract</button>
                        <button class="unlinkfromcontract" type="button" class="btn btn-primary">Unlink from contract</button>
                        <button type="button" class="btn btn-secondary" data-bs-dismiss="modal">Close</button>
                    </div>
                </div>
            </div>
        </div>
    |;
}

sub intranet_js {
    my ( $self ) = @_;

    return q|
    <script src="/api/v1/contrib/contracts/static/js/vendor.js"></script>
    <script src="/api/v1/contrib/contracts/static/js/biblio_details.js"></script>
    |;
}

sub api_routes {
    my ( $self, $args ) = @_;

    my $contracts_spec_str = $self->mbf_read('openapi.json');
    my $permissions_spec_str = $self->mbf_read('permissions.json');
    my $resources_spec_str = $self->mbf_read('resources.json');
    my $biblios_spec_str = $self->mbf_read('biblios.json');
    my $components_spec_str = $self->mbf_read('components.json');
    my $spec     = { %{decode_json($contracts_spec_str)}, %{decode_json($permissions_spec_str)}, %{decode_json($resources_spec_str)},  %{decode_json($biblios_spec_str)}, %{decode_json($components_spec_str)} };

    return $spec;
}

sub static_routes {
    my ( $self, $args ) = @_;

    my $spec_str = $self->mbf_read('staticapi.json');
    my $spec     = decode_json($spec_str);

    return $spec;
}

sub api_namespace {
    my ($self) = @_;

    return 'contracts';
}

sub add_marc_to_contract {
    my ( $self, $params ) = @_;
    my $resource = $params->{resource};

    my $permission = $resource->permission;
    my $contract = $permission->contract;
    my $biblionumber = $resource->biblionumber;

    my $biblio = Koha::Biblios->find($biblionumber);

    # If we cannot find a biblio its time to bail 
    unless ( $biblio ) {
        return;
    }

    my $contract_number = $contract->contract_number;
    my $rvn = $contract->rvn;
    my $permission_code = $permission->permission_code;

    my $record = $biblio->metadata->record;
    my @existing_542 = $record->field('542');

    #if the 542s, 542r, or 542q did not change, bail. 
    foreach my $field (@existing_542) {
        return 1
            if ( $field->subfield('s') // '' ) eq ( $contract_number // '' )
            && ( $field->subfield('r') // '' ) eq ( $permission_code // '' )
            && ( $field->subfield('q') // '' ) eq ( $rvn // '' );
    }

    # Remove any existing 542 with this exact contract_number AND permission_code
    foreach my $field (@existing_542) {
    
        my $existing_s = $field->subfield('s');
        my $existing_r = $field->subfield('r');

        next unless $existing_s && $existing_r;

        # Only remove if BOTH contract number AND permission code match
        my $matches = ($existing_s eq $contract_number && $existing_r eq $permission_code);
        
        if ($matches) {
            $record->delete_field($field);
        }
    }

    # Build the new 542 field
    my @subfields;
    push @subfields, ('q' => $rvn) if $rvn;
    push @subfields, ('r' => $permission_code) if $permission_code;
    push @subfields, ('s' => $contract_number) if $contract_number;

    if (@subfields) {
        my $field_542 = MARC::Field->new('542', ' ', ' ', @subfields);
        $record->insert_fields_ordered($field_542);
        C4::Biblio::ModBiblio($record, $biblionumber);
    }

    return 1;
}

sub remove_marc_from_contract {
    my ( $self, $params ) = @_;
    my $biblionumber = $params->{biblionumber};
    my $contract_number = $params->{contract_number};
    my $permission_code = $params->{permission_code};
    
    return unless $biblionumber;
    return unless $contract_number;
    
    my $biblio = Koha::Biblios->find($biblionumber);
    unless ($biblio) {
        return;
    }
    
    my $record = $biblio->metadata->record;
    
    # Find and remove the 542 field with this contract_number
    my @existing_542 = $record->field('542');
    my $removed = 0;
   
    foreach my $field (@existing_542) {
        my $existing_s = $field->subfield('s');
        my $existing_r = $field->subfield('r');

        #set a flag to see if we should remove
        my $should_remove = 0;

        if ($permission_code) {
        # Removing specific permission: match both contract number AND permission code
        my $matches_contract = ($existing_s && $existing_s eq $contract_number);
        my $matches_permission = ($existing_r && $existing_r eq $permission_code);
        
        $should_remove = ($matches_contract && $matches_permission);
        } else {
            $should_remove = ($existing_s && $existing_s eq $contract_number);
        }
        if ( $should_remove ) {
            $record->delete_field($field);
            $removed = 1;
        }
    }
    
    # Only save if we actually removed something
    if ($removed) {
        C4::Biblio::ModBiblio($record, $biblionumber);
    }
    
    return 1;
}

sub sync_all_resources_for_contract {
    my ( $self, $params ) = @_;
    my $contract_id = $params->{contract_id};
    my $old_contract_number = $params->{old_contract_number};

    # get the contract, and if we dont have one, exit. 
    my $contract = Koha::Contracts->find({ contract_id => $contract_id });
    return unless $contract;
   
    # if we are updating the contract number we need to remove the 542 entries with OLD contract number, if the contract number doesnt change remove the 542s using the current contract number 
    my $contract_number = $contract->contract_number;
    my $contract_number_for_removal = $old_contract_number || $contract_number;

    # get unique bibs for the contract, a bib can be linked many times to the same contract but with a different permission  
    # keep track of biblios that need work done with %biblios_to_clean
    my %biblios_to_clean;
    my $permissions = Koha::ContractPermissions->search({ contract_id => $contract_id });
    while (my $permission = $permissions->next) {
        my $resources = Koha::ContractResources->search({ permission_id => $permission->permission_id });
        while (my $resource = $resources->next) {
            $biblios_to_clean{$resource->biblionumber} = 1;
        }
    }
    
    # remove all related 542 entries, we will add new ones next
    my $contract_changed = $old_contract_number && $old_contract_number ne $contract_number;

    if ( $contract_changed ) {
	    foreach my $biblionumber (keys %biblios_to_clean) {
		$self->remove_marc_from_contract({
		    biblionumber => $biblionumber,
		    contract_number => $contract_number_for_removal
		});
	    }
    }
    # add the new and up-to-date 542 entries 
    $permissions->reset;
    while (my $permission = $permissions->next) {
        my $resources = Koha::ContractResources->search({ permission_id => $permission->permission_id });
        while (my $resource = $resources->next) {
            $self->add_marc_to_contract({ resource => $resource });
        }
    }
    
    return 1;
}

sub sync_all_permission_for_contract {
    my ( $self, $params ) = @_;
    my $permission_id = $params->{permission_id};
    my $old_permission_code = $params->{old_permission_code};
    my $old_contract_number = $params->{old_contract_number};
    
    # Get the permission and contract, if no permission on contract, exit
    my $permission = Koha::ContractPermissions->find({ permission_id => $permission_id });
    return unless $permission;
 
    my $contract = $permission->contract;
    my $contract_number = $contract->contract_number;
    my $permission_code = $permission->permission_code;
   
    #if permission or contract number values change, use the OLD values. If not, use the current/NEW values  
    my $permission_code_for_removal = $old_permission_code || $permission_code;
    my $contract_number_for_removal = $old_contract_number || $contract_number;
 
    # Get all biblios
    my %biblios_to_clean;
    my $resources = Koha::ContractResources->search({ permission_id => $permission_id });
    while (my $resource = $resources->next) {
        $biblios_to_clean{$resource->biblionumber} = 1;
    }

    # Remove the old 542 entries, to be replaced next 
    my $perm_changed     = $old_permission_code && $old_permission_code ne $permission_code;
    my $contract_changed = $old_contract_number && $old_contract_number ne $contract_number;

    if ( $perm_changed || $contract_changed ) {
	    foreach my $biblionumber (keys %biblios_to_clean) {
		$self->remove_marc_from_contract({
		    biblionumber => $biblionumber,
		    contract_number => $contract_number_for_removal,
		    permission_code => $permission_code_for_removal
		});
	    }
    }
    # replace with new 542
    $resources->reset;
    while (my $resource = $resources->next) {
        $self->add_marc_to_contract({ resource => $resource });
    }

    return 1;
}

1;
