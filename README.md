# KnowledgeHub AI

[Live application](https://knowledgehubai.nandes.tech) · [Report an issue](https://github.com/nandes007/knowledgehub-ai/issues/new) · [View open issues](https://github.com/nandes007/knowledgehub-ai/issues)

KnowledgeHub AI is a self-hostable knowledge assistant for teams, developed in public and intended for open-source collaboration. It turns internal documents into a searchable knowledge base so employees can ask questions and receive concise, source-cited answers.

The project addresses a common problem: important knowledge is often scattered across files or leaves with the people who created it. KnowledgeHub AI keeps that information accessible, searchable, and tied to its original source.

## Contents

- [What it does](#what-it-does)
- [How it works](#how-it-works)
- [Access model](#access-model)
- [Tech stack](#tech-stack)
- [Self-host with prebuilt images](#self-host-with-prebuilt-images)
- [Run locally with Docker](#run-locally-with-docker)
- [Run without Docker](#run-without-docker)
- [Configuration](#configuration)
- [Tests and quality checks](#tests-and-quality-checks)
- [Contributing](#contributing)
- [Deployment](#deployment)
- [Current limitations](#current-limitations)
- [License](#license)

## What it does

- Uploads PDF, DOCX, PPTX, and Markdown files, plus scanned PDFs and images (PNG, JPG, WEBP). A vision model reads scans, PDF pages with pictures, and images embedded in DOCX/PPTX.
- Converts, chunks, embeds, and indexes documents in the background.
- Combines semantic search with BM25 keyword search and reciprocal rank fusion.
- Streams answers to the browser with Server-Sent Events (SSE).
- Shows the source documents used for each answer.
- Saves conversations so users can return to previous work.
- Separates data by company and supports company-wide or department-only documents.
- One account can join several companies, each with its own owner, admin, or member role; people join by copyable invite links.
- Gives admins usage, document, and estimated LLM cost statistics.
- Includes rate limiting, strict CORS, security headers, structured logs, and database migrations.

## How it works

The main product loop is simple:

1. An administrator uploads a company document.
2. The API saves the file and immediately marks it as `processing`.
3. A background task converts the file to Markdown, splits it into chunks, creates embeddings, and writes the chunks to Qdrant.
4. The document becomes `ready` and can be searched.
5. An employee asks a question.
6. The retrieval pipeline finds relevant chunks allowed by the employee's company and department.
7. The LLM receives those chunks, recent conversation history, and grounding instructions.
8. The answer streams to the browser and is saved with its sources.

```mermaid
flowchart LR
    User[Employee] -->|upload document| API[FastAPI API]
    API --> Files[(Uploaded files)]
    API --> DB[(PostgreSQL)]
    API --> Ingest[Background ingestion]
    Ingest --> Convert[Convert and chunk]
    Convert --> Embed[Create embeddings]
    Embed --> Qdrant[(Qdrant vector store)]

    User -->|ask a question| API
    API --> Retrieve[Dense search + BM25 + RRF]
    Retrieve --> Qdrant
    API --> DB
    Retrieve --> LLM[OpenAI chat model]
    LLM -->|SSE token stream| User
```

PostgreSQL stores accounts, companies, departments, document metadata, conversations, and messages. Uploaded files (S3, or a local directory in development) are the source material, while Qdrant is a derived search index that `python -m app.cli reindex` rebuilds from those files.

## Access model

KnowledgeHub AI is multi-tenant. Accounts are global; a person signs up once and can belong to several companies, with a separate role and department in each. The active company is named by its slug in the URL (`/acme/knowledge`), so two companies can be open in two tabs. Data and retrieval are scoped to that company.

| Role | Responsibilities |
| --- | --- |
| Member | Chat with permitted knowledge and view their own conversations. Can leave the company. |
| Admin | Manage documents and departments, invite members, and edit or remove members. |
| Owner | Everything an admin does, plus promote/demote admins, transfer ownership, rename or delete the company. |
| Instance admin | Platform only: approve accounts, suspend or delete companies, see instance usage. Cannot read any company's documents or chats without an ordinary membership. |

Company documents are visible to everyone in that company. Department documents are available only to members of the matching department; owners and admins see every document in their company.

`SIGNUP_MODE` sets who may register: `open` (default, for a public demo), `approval` (an instance admin approves each account), or `closed` (invite links only). Optional per-company caps (`MAX_DOCUMENTS_PER_COMPANY`, `MAX_MESSAGES_PER_COMPANY_PER_DAY`, `MAX_COMPANIES_PER_USER`) protect a public instance and default to unlimited.

## Tech stack

| Area | Technology |
| --- | --- |
| Frontend | Next.js 16, React 19, TypeScript, Tailwind CSS 4 |
| Backend API | Python 3.12, FastAPI, Uvicorn |
| Relational data | PostgreSQL 16, SQLModel, SQLAlchemy, Alembic |
| Retrieval | Qdrant, OpenAI embeddings, BM25, reciprocal rank fusion |
| Document processing | MarkItDown, LangChain text splitters |
| Answer generation | OpenAI API with a provider abstraction |
| Authentication | JWT, Passlib, bcrypt |
| Streaming | Server-Sent Events |
| Testing | pytest, HTTPX, Vitest |
| Local runtime | Docker Compose |
| Production | Podman, nginx, Cloudflare, Ansible, Tailscale |

## Repository structure

```text
knowledgehub-ai/
├── backend/
│   ├── app/                 # FastAPI routes, models, services, and auth
│   ├── ingestion/           # conversion, chunking, and vector indexing
│   ├── alembic/             # database migrations
│   ├── evals/               # retrieval and RAGAS evaluation tools
│   └── tests/               # backend test suite
├── frontend/
│   ├── app/                 # Next.js routes and layouts
│   ├── components/          # product UI components
│   └── lib/                 # API, auth, and SSE clients
├── deploy/ansible/          # production provisioning and deployment
├── docs/                    # architecture, API, evaluation, and deployment docs
├── docker-compose.yml       # local development stack
└── .env.example             # documented environment variables
```

## Self-host with prebuilt images

No clone or build needed, only Docker with the Compose plugin:

```bash
curl -fsSL https://raw.githubusercontent.com/nandes007/knowledgehub-ai/main/install.sh | sh
```

This creates `./knowledgehub/` with `docker-compose.yml` and `knowledgehub.env` (database password and JWT secret generated). Set `OPENAI_API_KEY` in `knowledgehub.env`, then re-run the installer or start the stack:

```bash
cd knowledgehub
docker compose --env-file knowledgehub.env up -d
```

The app is served at <http://localhost>, with the API under `/api`. Set `SITE_ADDRESS=kh.example.com` for automatic HTTPS. Re-running the installer upgrades to the latest images and keeps `knowledgehub.env`; pin a version with `APP_RELEASE`. Create the first instance admin as described [below](#create-the-first-instance-admin), adding `--env-file knowledgehub.env` to the command.

Images are published to GHCR (`ghcr.io/nandes007/knowledgehub-backend` and `-frontend`) on every `v*` tag.

## Run locally with Docker

### Prerequisites

- Git
- Docker with the Compose plugin
- An OpenAI API key

Clone the repository and create your local environment file:

```bash
git clone https://github.com/nandes007/knowledgehub-ai.git
cd knowledgehub-ai
cp .env.example .env
```

Set at least these values in `.env`:

```dotenv
OPENAI_API_KEY=your-openai-api-key
JWT_SECRET=replace-this-with-a-long-random-value
```

You can generate a development JWT secret with:

```bash
openssl rand -hex 32
```

Build and start the application, then apply the database migrations:

```bash
docker compose up --build -d
docker compose exec backend alembic upgrade head
```

Use `docker compose logs -f` to follow the application logs.

The services will be available at:

| Service | URL |
| --- | --- |
| Web application | <http://localhost:3000> |
| API | <http://localhost:8000> |
| Interactive API docs | <http://localhost:8000/docs> |
| Health check | <http://localhost:8000/healthz> |
| PostgreSQL | `localhost:5432` |

### Create the first instance admin

Bootstrap one instance admin to manage accounts and companies:

```bash
docker compose exec backend python -m app.cli create-instance-admin \
  --email admin@example.com \
  --password 'replace-with-a-secure-password'
```

Then:

1. Register at <http://localhost:3000/register> (or sign in as the instance admin).
2. Create a company; you become its owner.
3. Invite teammates from the company's Admin → Members tab and send them the copied link.
4. Instance administration lives at <http://localhost:3000/instance> (pending approvals in `approval` mode, suspending companies).

Stop the stack with `docker compose down`. Add `--volumes` only when you intentionally want to delete the local PostgreSQL, Qdrant, and upload data.

## Run without Docker

For development directly on the host, install Python 3.12+, [uv](https://docs.astral.sh/uv/), Node.js 22+, and PostgreSQL 16. Create `.env` as described above and make sure its `DATABASE_URL` points to your local database.

Start the backend:

```bash
cd backend
uv sync --extra dev
uv run alembic upgrade head
uv run uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

In another terminal, start the frontend:

```bash
cd frontend
npm ci
npm run dev
```

The backend reads the repository root `.env` even when it is started from `backend/`.

## Configuration

Copy `.env.example` rather than committing a real `.env`. The main settings are:

| Variable | Purpose | Local default |
| --- | --- | --- |
| `DATABASE_URL` | SQLAlchemy/psycopg PostgreSQL connection URL | Local PostgreSQL |
| `OPENAI_API_KEY` | Creates embeddings and generated answers | Required |
| `CHAT_MODEL` | OpenAI chat model | `gpt-4o-mini` |
| `EMBEDDING_MODEL` | OpenAI embedding model | `text-embedding-3-small` in `.env.example` |
| `HYBRID_SEARCH` | Enables dense + BM25 retrieval with RRF | `true` |
| `JWT_SECRET` | Signs authentication tokens | Must be changed |
| `JWT_EXPIRE_MINUTES` | Authentication token lifetime | `1440` |
| `CORS_ORIGINS` | Comma-separated permitted frontend origins | `http://localhost:3000` |
| `NEXT_PUBLIC_API_URL` | API URL used by the browser | `http://localhost:8000` |
| `QDRANT_URL` | Qdrant server; empty uses embedded Qdrant in `QDRANT_PATH` | empty |
| `QDRANT_API_KEY` | Qdrant server API key | empty |
| `QDRANT_PATH` | Embedded Qdrant directory | `./.qdrant` |
| `S3_BUCKET` | Store uploads in S3; empty uses `UPLOAD_DIR` | empty |
| `UPLOAD_DIR` | Uploaded source file directory | `./uploads` |
| `MAX_UPLOAD_SIZE_MB` | Maximum document size | `25` |

Do not change `EMBEDDING_MODEL` after documents have been indexed unless you also rebuild the index with `python -m app.cli reindex`. Vectors created by different embedding models are not compatible.

## Tests and quality checks

Backend:

```bash
cd backend
uv sync --extra dev
uv run pytest
```

Frontend:

```bash
cd frontend
npm ci
npm test
npm run lint
npm run build
```

Retrieval evaluation is separate from the normal test suite and may call the OpenAI API:

```bash
cd backend
uv sync --extra evals
uv run python -m evals.run_retrieval_metrics
uv run python -m evals.run_ragas
```

See [`docs/evals.md`](docs/evals.md) for the dataset, baseline results, experiments, and limitations.

## API and architecture notes

- The backend API contract is documented in [`docs/api-contract.md`](docs/api-contract.md).
- Production uses a Qdrant server (`deploy/ansible/qdrant.yml`). Development and tests use embedded Qdrant, which locks its directory to one process.
- Document ingestion currently uses FastAPI `BackgroundTasks`. It is suitable for the current single-replica deployment, but it is not a durable distributed job queue.
- The current LLM provider implementation uses OpenAI. The service boundary in `backend/app/services/llm.py` is intended to make additional providers possible.
- Generated answers are instructed to use retrieved company context and to say when the knowledge base does not contain an answer.
- Database schema changes must be made through Alembic migrations.

More detail is available in [`docs/architecture.md`](docs/architecture.md).

## Contributing

Contributions are welcome from developers, designers, technical writers, and people interested in knowledge management or retrieval-augmented generation.

### Before starting

1. Search the [open issues](https://github.com/nandes007/knowledgehub-ai/issues) to avoid duplicate work.
2. For a bug fix, describe the current behavior, expected behavior, and a reliable way to reproduce it.
3. For a large feature or architecture change, open an issue first so its scope and approach can be discussed before implementation.
4. Never include API keys, database passwords, `.env` files, uploaded company documents, or other private data in an issue or commit.

Good first contributions include documentation fixes, accessibility improvements, focused test coverage, support for additional document formats, retrieval evaluation cases, and clearly scoped issues labeled for contributors.

### Development workflow

1. Fork the repository and clone your fork.
2. Create a focused branch from `main`:

   ```bash
   git checkout -b fix/short-description
   ```

3. Follow the local setup instructions and make one focused change.
4. Add or update tests when behavior changes.
5. Run the relevant backend and frontend checks listed above.
6. Update documentation and `docs/api-contract.md` when an API changes.
7. Push the branch and open a pull request against `main`.

A useful pull request explains the problem, the resulting behavior, how it was tested, and any migration or configuration changes. Link the related issue with `Closes #123` when appropriate. Keep unrelated formatting or refactoring out of the same pull request so reviewers can assess the change clearly.

### Database changes

Create a new Alembic revision for schema changes; do not edit an already-applied migration:

```bash
cd backend
uv run alembic revision --autogenerate -m "describe the change"
uv run alembic upgrade head
```

Review generated migrations before committing them and include upgrade-path tests for changes that transform existing data.

## Deployment

The public deployment uses an IPv6-capable VPS, rootless Podman, nginx, Cloudflare, PostgreSQL, and Tailscale. Ansible playbooks under `deploy/ansible/` configure the host, application, database, backups, firewall, and private network access.

Deployment is environment-specific and requires encrypted secrets. Start with [`docs/deployment-plan.md`](docs/deployment-plan.md) and never commit a decrypted `deploy/ansible/vault.yml`.

## Project documentation

- [`docs/architecture.md`](docs/architecture.md) — system design, data model, retrieval, and backups
- [`docs/api-contract.md`](docs/api-contract.md) — endpoint and SSE response contract
- [`docs/evals.md`](docs/evals.md) — retrieval and answer-quality evaluation
- [`docs/deployment-plan.md`](docs/deployment-plan.md) — production infrastructure and operational checks
- [`knowledgehub-ai.md`](knowledgehub-ai.md) — original product and implementation plan
- [`tasks/`](tasks/) — historical implementation tasks and milestone notes

The GitHub issue tracker is the current source for proposed work and contributor discussion.

## Current limitations

- Qdrant runs on the same server as the app, so that server is still a single point of failure for search.
- Background ingestion is not resumed automatically if the process stops mid-job.
- Vision OCR skips pictures smaller than 5% of a PDF page (logos, icons), so very small screenshots are not read.
- The evaluation corpus is synthetic and still small compared with a production company knowledge base.
- The project currently supports OpenAI as its LLM and embedding provider.

These constraints are deliberate for the current scale and are useful areas for future contribution.

## License

This repository does not currently include a software license. Contributions are welcome, but reuse and redistribution terms are not formally granted until a license is added. If you maintain the project, choose an OSI-approved license before presenting it as fully open source.
