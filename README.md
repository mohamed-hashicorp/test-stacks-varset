# KB: Using Variable Sets with Terraform Stacks

## The error

When you assign a Variable Set variable that is marked **both Sensitive and Ephemeral** to
a Terraform Stack, the apply step crashes with:

```
Error: Failed to serialize a *stacks.AppliedChange value for recording in the
updated state: encoding new state for var.tfe_license in component.compute in
preparation for saving it: : unhandled value marks
cty.NewValueMarks(marks.Sensitive, marks.Ephemeral) (this is a bug in Terraform).
```

The plan succeeds — the value is only read during planning. The crash happens at **apply**
time when Terraform tries to persist the applied-change record for the variable.

---

## Root cause

The state-serialisation path in the stacks runtime performs a type switch on a value's
marks. It handles `marks.Sensitive` and `marks.Ephemeral` as separate cases, but has no
case for the combined set `{marks.Sensitive, marks.Ephemeral}`, so the default
`unhandled` error branch is hit.

```go
// simplified pseudocode from internal/stacks/stackruntime
switch marks {
case marks.Sensitive:  // ✅ handled
case marks.Ephemeral:  // ✅ handled
default:               // ❌ both marks together land here → crash
    return fmt.Errorf("unhandled value marks %v (this is a bug in Terraform)", marks)
}
```

---

## Broken example — what triggers the bug

### How the Variable Set is configured in HCP Terraform

| Field     | Value                       |
|-----------|-----------------------------|
| Key       | `tfe_license`               |
| Category  | Terraform                   |
| Sensitive | ✅                          |
| Ephemeral | ✅  ← **this is the trigger** |

### `stack.tfstack.hcl` — variable declared with both marks

```hcl
variable "tfe_license" {
  type      = string
  sensitive = true
  ephemeral = true   # <-- combined with sensitive, this triggers the bug
}

component "compute" {
  source = "./modules/compute"
  inputs = {
    tfe_license = var.tfe_license   # sensitive+ephemeral value flows here
  }
  providers = {
    aws = provider.aws.this
  }
}
```

### `modules/compute/main.tf` — value written to state

```hcl
resource "aws_ssm_parameter" "license_ref" {
  name  = "/terraform/license/installed"
  type  = "SecureString"
  value = var.tfe_license   # writing the sensitive+ephemeral value to state → crash
}
```

**Result:** `terraform stacks apply` crashes with the `unhandled value marks` error.

---

## Working example — how to fix it

The fix has two parts:

1. **Remove `ephemeral = true`** from the stack-layer variable declaration (or from the
   Variable Set setting in HCP Terraform UI). The variable stays `sensitive = true` so
   it is still redacted in logs.
2. **Use `nonsensitive()` when writing the value to state** via `terraform_data` (or any
   resource whose `input` would otherwise carry a sensitive mark into the state record).

### Variable Set configuration (fixed)

| Field     | Value     |
|-----------|-----------|
| Key       | `tfe_license` |
| Category  | Terraform |
| Sensitive | ✅        |
| Ephemeral | ❌  ← removed |

### `store` block — reading from the Variable Set

Declare a `store` block in the deploy file to pull variables directly from the Variable
Set without marking them ephemeral:

```hcl
# main.tfdeploy.hcl
store "varset" "secrets" {
  name     = "secrets"
  category = "terraform"
}

deployment "test" {
  inputs = {
    tfe_license = store.varset.secrets.stable.tfe_license
  }
}
```

> `store.varset.<name>.stable.<key>` reads the current (non-ephemeral) value from the
> named Variable Set. Using `.stable` (instead of `.ephemeral`) avoids the ephemeral mark.

### Stack variable — sensitive only, no ephemeral

```hcl
# main.tfcomponent.hcl  (stack layer)
variable "tfe_license" {
  type      = string
  sensitive = true   # ✅ sensitive only — no ephemeral
}

component "network" {
  source = "./tfe"
  inputs = {
    tfe_license = var.tfe_license
  }
  providers = {
    null      = provider.null.this
    terraform = provider.terraform.this
  }
}
```

### Module variable and resource — use `nonsensitive()` when writing to state

```hcl
# tfe/main.tf  (child module)
variable "tfe_license" {
  type      = string
  sensitive = true
}

output "tfe_license" {
  value     = var.tfe_license
  sensitive = true
}

# terraform_data persists a value in state; wrap with nonsensitive() so the
# serialiser does not encounter an unhandled sensitive mark at apply time.
resource "terraform_data" "license" {
  input = nonsensitive(var.tfe_license)
}
```

**Result:** `terraform stacks apply` completes successfully.

---

## Side-by-side comparison

| | Broken | Fixed |
|---|---|---|
| Variable Set: Ephemeral flag | ✅ ON | ❌ OFF |
| Stack variable `ephemeral = true` | Yes | No |
| How the varset is read | Direct input injection | `store "varset"` block |
| Value written to state via | `aws_ssm_parameter.value` | `terraform_data.input` + `nonsensitive()` |
| `terraform stacks plan` | ✅ succeeds | ✅ succeeds |
| `terraform stacks apply` | ❌ crashes | ✅ succeeds |

---

## Workarounds (while waiting for an upstream fix)

**Option A — recommended:** Remove the Ephemeral flag from the Variable Set variable in
the HCP Terraform UI, and remove `ephemeral = true` from the stack variable declaration.
Use `sensitive = true` alone.

**Option B:** Keep ephemeral in the Variable Set but use the `store "varset"` block with
`.stable.<key>` (not `.ephemeral.<key>`) to avoid injecting the ephemeral mark into the
stack-variable value.

**Option C:** If the variable value must flow into a resource, wrap it with
`nonsensitive()` before passing it to any resource attribute that ends up in state. Only
do this when you understand the security implication (the value will appear in the state
file in plain text).

---

## Repository layout

```
.
├── stack.tfstack.hcl          # Broken example — sensitive+ephemeral variable
├── deployments.tfdeploy.hcl   # Deployment wiring for the broken example
├── testing.tfvars.example     # Copy to testing.tfvars for local reproduction
├── modules/
│   └── compute/
│       ├── main.tf            # Writes value to state → triggers the crash
│       ├── variables.tf
│       └── outputs.tf
└── README.md                  # This file
```

The files in this repo reproduce the **broken** behaviour. The **working** example
(from `~/Downloads/tfe`) uses the `store "varset"` pattern and `nonsensitive()` described
above.

---

## Reproducing the error locally

```bash
# 1. Copy and fill in the vars file
cp testing.tfvars.example testing.tfvars
# set tfe_license to any string (dummy value is fine for local repro)

# 2. Plan — this will succeed
terraform stacks plan  -var-file=testing.tfvars

# 3. Apply — this will crash with the unhandled-marks error
terraform stacks apply -var-file=testing.tfvars
```

## Uploading the working config to HCP Terraform

```bash
# Lock providers for all target platforms
terraform stacks providers-lock \
  -platform=linux_amd64 \
  -platform=darwin_amd64 \
  -platform=windows_amd64

# Upload the stack configuration
terraform stacks configuration upload \
  -organization-name "<your-org>" \
  -project-name "<your-project>" \
  -stack-name "<your-stack>"
```
