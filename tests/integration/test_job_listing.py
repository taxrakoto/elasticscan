"""Production listing contract and isolated PostgreSQL verification."""
import asyncio
import json
import os
import unittest
from unittest.mock import patch
from urllib.parse import urlencode
from uuid import uuid4

from alembic import command
from alembic.config import Config
from sqlalchemy import create_engine
from sqlalchemy.exc import OperationalError

from app.api.dependencies import get_session_factory
from app.core.auth import get_token_validator
from app.core.team import TeamSettings, get_team_settings
from app.db.session import database_url, make_engine, make_session_factory
from app.main import app
from app.models import Job
from tests.auth_support import get
from tests.retrieval_contract import PUBLIC_FIELDS, retrieval_example
from tests.token_fixtures import TokenFixtures


class ListingOpenAPITests(unittest.TestCase):
    def test_listing_documents_filters_security_and_response(self):
        document = app.openapi()
        operation = document['paths']['/scan']['get']
        self.assertTrue(operation['security'])
        for code in ('200', '401', '403', '422', '503'):
            self.assertIn(code, operation['responses'])

        parameters = {
            item['name']: item
            for item in operation['parameters']
            if item['in'] == 'query'
        }
        self.assertEqual(set(parameters), {'status', 'scan_type'})
        for name, expected in (
            (
                'status',
                ['pending', 'running', 'completed', 'failed', 'cancelled'],
            ),
            ('scan_type', ['zap']),
        ):
            alternatives = parameters[name]['schema']['anyOf']
            values = next(
                value for value in alternatives
                if value.get('type') == 'string'
            )
            actual = (
                values['enum'] if 'enum' in values
                else [values['const']]
            )
            self.assertEqual(actual, expected)

        schema = document['components']['schemas']['JobListResponse']
        self.assertEqual(
            set(schema['properties']), {'items', 'next_cursor'},
        )
        self.assertEqual(
            schema['properties']['next_cursor']['type'], 'null',
        )


@unittest.skipUnless(
    os.environ.get('RUN_POSTGRES_TESTS') == '1',
    'Set RUN_POSTGRES_TESTS=1 for real PostgreSQL tests',
)
class JobListingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tokens = TokenFixtures()

    def setUp(self):
        self.schema = 'test_listing_' + uuid4().hex
        self.admin = make_engine()
        self.addCleanup(self.admin.dispose)
        with self.admin.begin() as connection:
            connection.exec_driver_sql(f'CREATE SCHEMA "{self.schema}"')
        self.addCleanup(self.drop_schema)

        self.engine = create_engine(
            database_url(),
            connect_args={
                'options': f'-c search_path={self.schema} -c timezone=UTC',
            },
        )
        self.addCleanup(self.engine.dispose)
        self.sessions = make_session_factory(self.engine)
        config = Config('alembic.ini')
        with self.engine.begin() as connection:
            config.attributes['connection'] = connection
            command.upgrade(config, 'head')

        previous = dict(app.dependency_overrides)

        def restore():
            app.dependency_overrides.clear()
            app.dependency_overrides.update(previous)

        self.addCleanup(restore)
        app.dependency_overrides[get_session_factory] = (
            lambda: self.sessions
        )
        app.dependency_overrides[get_token_validator] = (
            lambda: self.tokens.validator()
        )
        app.dependency_overrides[get_team_settings] = (
            lambda: TeamSettings()
        )

    def drop_schema(self):
        with self.admin.begin() as connection:
            connection.exec_driver_sql(
                f'DROP SCHEMA "{self.schema}" CASCADE'
            )

    def authorization(self, subject='alice', teams=('team-alpha',)):
        return 'Bearer ' + self.tokens.sign(
            self.tokens.claims(sub=subject, team_ids=list(teams))
        )

    def request(self, authorization, filters=None, headers=()):
        code, _, raw = asyncio.run(get(
            app,
            authorization,
            path='/scan',
            extra_headers=headers,
            query_string=urlencode(filters or {}).encode(),
        ))
        return code, json.loads(raw)

    def create_job(
        self, state='pending', team='team-alpha',
        creator='alice', scan_type='zap',
    ):
        data = retrieval_example(state)
        data['job_id'] = uuid4()
        data['scan_type'] = scan_type
        with self.sessions.begin() as session:
            session.add(Job(
                **data,
                team_id=team,
                created_by=creator,
                parameters={'url': 'https://approved.example.invalid/'},
            ))
        return str(data['job_id'])

    def test_team_members_share_jobs_and_other_teams_are_excluded(self):
        alpha = {
            self.create_job(),
            self.create_job(creator='alice-peer'),
        }
        beta = self.create_job(team='team-beta', creator='bob')

        for subject in ('alice', 'alice-peer'):
            code, body = self.request(self.authorization(subject))
            self.assertEqual(code, 200)
            self.assertEqual(set(body), {'items', 'next_cursor'})
            self.assertIsNone(body['next_cursor'])
            self.assertEqual(
                {item['job_id'] for item in body['items']}, alpha,
            )
            for item in body['items']:
                self.assertEqual(set(item), PUBLIC_FIELDS)

        code, body = self.request(
            self.authorization('bob', ('team-beta',)),
        )
        self.assertEqual(code, 200)
        self.assertEqual(
            [item['job_id'] for item in body['items']], [beta],
        )

        code, body = self.request(
            self.authorization(teams=('team-empty',)),
        )
        self.assertEqual(code, 200)
        self.assertEqual(body, {'items': [], 'next_cursor': None})

    def test_status_scan_type_and_combined_filters(self):
        states = ('pending', 'running', 'completed', 'failed', 'cancelled')
        identifiers = {
            state: self.create_job(state) for state in states
        }
        # Storage-only fixture; no extra scanner is exposed by the API.
        self.create_job(scan_type='future-tool')
        self.create_job(team='team-beta', creator='bob')

        for state in states:
            for filters in (
                {'status': state, 'scan_type': 'zap'},
                {'status': state},
            ):
                code, body = self.request(
                    self.authorization(), filters,
                )
                self.assertEqual(code, 200)
                expected = {identifiers[state]}
                actual = {item['job_id'] for item in body['items']}
                if filters == {'status': 'pending'}:
                    self.assertEqual(len(actual), 2)
                    self.assertTrue(expected.issubset(actual))
                else:
                    self.assertEqual(actual, expected)

        code, body = self.request(
            self.authorization(), {'scan_type': 'zap'},
        )
        self.assertEqual(code, 200)
        self.assertEqual(
            {item['job_id'] for item in body['items']},
            set(identifiers.values()),
        )

    def test_invalid_filters_do_not_query_jobs(self):
        with patch('app.api.routes.scans.list_team_jobs') as lookup:
            for filters in (
                {'status': 'unknown'},
                {'status': ''},
                {'scan_type': 'trivy'},
                {'scan_type': ''},
            ):
                code, body = self.request(
                    self.authorization(), filters,
                )
                self.assertEqual(code, 422)
                self.assertEqual(
                    body['detail'][0]['loc'],
                    ['query', next(iter(filters))],
                )
            lookup.assert_not_called()

    def test_denied_callers_do_not_query_jobs(self):
        expired = 'Bearer ' + self.tokens.sign(
            self.tokens.claims(
                sub='alice', team_ids=['team-alpha'], exp=1,
            )
        )
        cases = (
            (None, (), 401),
            ('Bearer malformed', (), 401),
            (expired, (), 401),
            (self.authorization(teams=()), (), 403),
            (
                self.authorization(teams=('team-alpha', 'team-beta')),
                (),
                403,
            ),
            (
                self.authorization(),
                ((b'x-team-id', b'team-beta'),),
                403,
            ),
        )
        with patch('app.api.routes.scans.list_team_jobs') as lookup:
            for authorization, headers, expected in cases:
                code, _ = self.request(
                    authorization, headers=headers,
                )
                self.assertEqual(code, expected)
            lookup.assert_not_called()

    def test_multi_team_selection_controls_listing(self):
        alpha = self.create_job()
        beta = self.create_job(team='team-beta', creator='bob')
        authorization = self.authorization(
            teams=('team-alpha', 'team-beta'),
        )
        for team, expected in (
            (b'team-alpha', alpha),
            (b'team-beta', beta),
        ):
            code, body = self.request(
                authorization,
                headers=((b'x-team-id', team),),
            )
            self.assertEqual(code, 200)
            self.assertEqual(
                [item['job_id'] for item in body['items']], [expected],
            )

    def test_storage_and_serialization_failures_return_safe_503(self):
        failure = OperationalError(
            'sensitive SQL', {}, Exception('password=secret'),
        )
        invalid = retrieval_example('completed')
        invalid['result'] = {'high': -1, 'medium': 0, 'low': 0}

        for options in (
            {'side_effect': failure},
            {'return_value': [invalid]},
        ):
            with patch(
                'app.api.routes.scans.list_team_jobs', **options,
            ):
                code, body = self.request(self.authorization())
            self.assertEqual(code, 503)
            self.assertEqual(body, {
                'detail': 'Job listing is temporarily unavailable',
            })
