# One line on purpose: foreman/keeper builds this to give the release a local tag (CREW_IMAGE), which rollback needs.
# The base is pinned by tag and digest (multi-arch index). To upgrade, change the digest in one PR and say why.
FROM freshrss/freshrss:latest@sha256:31b0acfcb8e11600aa6ce697ff8d9d7ea620c85d766e5e764f487b433d20d066
