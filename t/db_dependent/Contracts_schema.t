#!/usr/bin/env perl

# This file is part of the Contracts plugin
#
# The Contracts plugin is free software; you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 3 of the License, or
# (at your option) any later version.
#
# The Contracts plugin is distributed in the hope that it will be useful, but
# WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with the Contracts plugin; if not, see <https://www.gnu.org/licenses>.

use Modern::Perl;

use Test::More tests => 3;
use Test::NoWarnings;

use Scalar::Util qw( refaddr );

use Koha::Database;

BEGIN {
    use_ok('Koha::Plugin::Com::ByWaterSolutions::Contracts');
}

subtest 'Compiling the plugin again keeps the schema in use' => sub {

    plan tests => 3;

    my $schema = Koha::Database->new->schema;
    $schema->storage->txn_begin;

    # As Koha does when installing or upgrading plugins (Koha::Plugins::InstallPlugins)
    {
        local $SIG{__WARN__} = sub { };    # Subroutines redefined
        delete $INC{'Koha/Plugin/Com/ByWaterSolutions/Contracts.pm'};
        require Koha::Plugin::Com::ByWaterSolutions::Contracts;
    }

    is( refaddr( Koha::Database->new->schema ), refaddr($schema), 'The schema is not replaced' );
    ok(
        Koha::Database->new->schema->storage->transaction_depth > 0,
        'The transaction in progress is kept, on the schema in use'
    );
    ok(
        ( grep { $_ eq 'KohaPluginComBywatersolutionsContractsContract' } $schema->sources ),
        'The schema in use has the classes of the plugin'
    );

    $schema->storage->txn_rollback;
};
