def notify(status){
	emailext (
		body: '$DEFAULT_CONTENT',
		recipientProviders: [
			[$class: 'CulpritsRecipientProvider'],
			[$class: 'DevelopersRecipientProvider'],
			[$class: 'RequesterRecipientProvider']
		],
		replyTo: '$DEFAULT_REPLYTO',
		subject: '$DEFAULT_SUBJECT',
		to: '$DEFAULT_RECIPIENTS'
	)
}

@NonCPS
def jobLabels(jobName) {
	def parts = jobName.split(/\/{1}/)
	return [
		group: parts[0],
		name: (parts.length > 1 ? parts[1] : parts[0]).replace('%2F', ' ')
	]
}

def notifyFailure(labels, target) {
	currentBuild.result = 'FAILURE'
	discordSend description: "Build Failed: ${labels.name} #${env.BUILD_NUMBER} Target: ${target}", customUsername: "AmigaDev", customAvatarUrl: "https://avatars.githubusercontent.com/u/34406884?s=400&u=770fb7263ff469e25bb120eb2c0e44a16beda385&v=4", footer: "AmigaDev CI/CD", link: env.BUILD_URL, result: 'FAILURE', title: "[${labels.group}] Build Failed: ${labels.name} #${env.BUILD_NUMBER}", webhookURL: env.AMIGADEV_WEBHOOK
	notify("Build Failed: ${labels.name} #${env.BUILD_NUMBER} Target: ${target}")
}

@NonCPS
def releaseSuffix(tag, repos) {
	// Use the branches recorded at the release, even if a Jenkins branch build
	// uses an override. The actual checkout is pinned by RELEASE_TAG.
	def versions = [:]
	for (line in repos.readLines()) {
		def fields = line.tokenize()
		if (fields.size() >= 3 && fields[0] in ['gcc', 'binutils']) {
			versions[fields[0]] = fields[2].replaceFirst(/^amiga-?/, '')
		}
	}
	for (module in ['gcc', 'binutils']) {
		if (!(versions[module] ==~ /[0-9]+(\.[0-9]+)+/)) {
			throw new IllegalArgumentException("Invalid ${module} version in default-repos")
		}
	}
	// v16.2-rc29 -> rc29. Keep the version for a final tag such as v16.2.
	def name = tag.substring(1).replaceFirst(/^[0-9.]+-/, '')
	return "-${name}-gcc${versions.gcc}-binutils${versions.binutils}"
}

def latestRelease() {
	// A shallow checkout can lack newer tags. Order rc10 after rc9, and the
	// final release after its candidates. Query again just before promotion.
	def tags = sh(returnStdout: true, script: '''
		git -c versionsort.suffix=-rc ls-remote --tags --refs --sort=-v:refname \
			https://github.com/AmigaPorts/m68k-amigaos-gcc.git 'refs/tags/v[0-9]*'
	''').trim()
	if (!tags) {
		error('No release tags found')
	}
	return tags.readLines()[0].tokenize()[1].replaceFirst('^refs/tags/', '')
}

def buildStep(conf, platform, tag, release) {
	def image = "${conf.DockerRoot}/${conf.DockerImage}:${tag}_${platform}"
	def buildArgs = "--build-arg TARGET=${conf.Target} --build-arg BUILD_OS=${conf.BuildParam} " +
		"--build-arg BUILD_PFX=${conf.Target} --build-arg PATHPREFIX=${conf.PathPrefix} --build-arg PREFIX=${conf.PathPrefix} " +
		"--network=host --pull -f ${conf.Dockerfile}"

	checkout scm
	if (release) {
		sh 'test "$(git rev-parse HEAD)" = "$(git rev-parse --verify "refs/tags/$TAG_NAME^{commit}")"'
	}
	sh 'git submodule update --init --recursive dependencies/toolchains'

	// Keep images with restricted SDKs on the builder, even for release tags.
	if (!release || !conf.Publish) {
		def refs = release ? "--build-arg RELEASE_TAG=${release}" :
			"--build-arg GCC_BRANCH=${conf.GCCBranch} --build-arg BINUTILS_BRANCH=${conf.BinutilsBranch}"
		stage("Build ${image} locally") {
			docker.build(image, "${buildArgs} ${refs} .")
		}
		return
	}

	docker.withRegistry('https://index.docker.io/v1/', 'dockerhub') {
		stage("Build and squash ${image}") {
			sh """#!/bin/bash
				set -euo pipefail
				mkdir -p tmp
				PODMAN_ROOT=\$(mktemp -d "\$PWD/tmp/podman-XXXXXX")
				PODMAN_RUNROOT=\$(mktemp -d /tmp/podman-run-XXXXXX)

				run_podman() {
					podman --root "\$PODMAN_ROOT" --runroot "\$PODMAN_RUNROOT" "\$@"
				}

				cleanup_podman() {
					set +e
					run_podman system reset --force
					# Rootless overlay can leave files owned by subordinate UIDs.
					if [ -e "\$PODMAN_ROOT" ]; then
						podman unshare rm -rf "\$PODMAN_ROOT"
					fi
					rm -rf "\$PODMAN_RUNROOT"
				}
				trap cleanup_podman EXIT

				run_podman build ${buildArgs} --build-arg RELEASE_TAG=${release} --squash-all -t ${image} .
				run_podman push ${image} docker-daemon:${image}
				run_podman image rm -f ${image}
			"""
		}
		stage("Push ${image}") {
			docker.image(image).push()
		}
	}
}

def buildManifest(conf, tag, release) {
	def image = "${conf.DockerRoot}/${conf.DockerImage}"
	docker.withRegistry('https://index.docker.io/v1/', 'dockerhub') {
		def sources = []
		conf.Platforms.each { platform ->
			def source = "${image}:${tag}_${platform}"
			sh "docker pull ${source}"
			sources << source
		}
		pushManifest("${image}:${tag}", sources)
		if (release == latestRelease()) {
			pushManifest("${image}:${conf.DockerTag}", sources)
		}
	}
}

def pushManifest(name, sources) {
	sh "docker manifest create ${name} ${sources.join(' ')}"
	sh "docker manifest push --purge ${name}"
}

def targets = ['all', 'm68k-amigaos', 'ppc-amigaos', 'ppc-morphos', 'ppc-warpos']
def command = '/jenkins[ \\t]+(' + targets.join('|') + ')\\s*'
properties([
	parameters([choice(name: 'TARGET', choices: targets,
		description: 'Build all cross images or one compiler target')]),
	pipelineTriggers(env.CHANGE_ID ? [issueCommentTrigger(command)] : []),
	disableConcurrentBuilds()
])

def selected = params.TARGET ?: 'all'
def release = env.TAG_NAME?.trim()
if (env.CHANGE_ID) {
	// Register the trigger on the initial PR run, then wait for a collaborator.
	def comment = env.GITHUB_COMMENT ?: ''
	if (!currentBuild.getBuildCauses('org.jenkinsci.plugins.pipeline.github.trigger.IssueCommentCause') ||
		!(comment ==~ command)) {
		echo 'Comment /jenkins all or /jenkins <target> on this PR to build locally'
		return
	}
	selected = comment.tokenize()[1]
	release = null
	echo "Building ${selected} for PR #${env.CHANGE_ID} at the request of ${env.GITHUB_COMMENT_AUTHOR}"
} else if (release && !(release ==~ /v[0-9][0-9A-Za-z._-]*/)) {
	echo 'Skipping non-release tag'
	return
} else if (!release && !currentBuild.getBuildCauses('hudson.model.Cause$UserIdCause')) {
	echo 'Use Build with Parameters to build a branch locally'
	return
}

node('master') {
	def labels = jobLabels(env.JOB_NAME)
	def revision = checkout scm
	def project = readJSON file: 'JenkinsEnv.json'
	def suffix = release ? releaseSuffix(release, readFile('default-repos')) : "-local-${revision.GIT_COMMIT.take(12)}"

	env.COMMIT_MSG = sh(script: 'git log -1 --pretty=%B', returnStdout: true).trim()
	discordSend description: "${env.COMMIT_MSG}", customUsername: "AmigaDev", customAvatarUrl: "https://avatars.githubusercontent.com/u/34406884?s=400&u=770fb7263ff469e25bb120eb2c0e44a16beda385&v=4", footer: "AmigaDev CI/CD", link: env.BUILD_URL, result: currentBuild.currentResult, title: "[${labels.group}] Build Started: ${labels.name} #${env.BUILD_NUMBER}", webhookURL: env.AMIGADEV_WEBHOOK

	def branches = [:]
	project.builds.each { conf ->
		if (!conf.Target?.trim() || conf.Target != conf.DockerTag) {
			error("Invalid target for ${conf.DockerTag} in JenkinsEnv.json")
		}
		if (selected == 'all' || selected == conf.Target) {
			def tag = "${conf.DockerTag}${suffix}"
			branches["Build ${tag}"] = {
				try {
					def platforms = [:]
					conf.Platforms.each { platform ->
						platforms["Build ${tag}_${platform}"] = {
							node(platform) {
								buildStep(conf, platform, tag, release)
							}
						}
					}
					parallel platforms
					if (release && conf.Publish) {
						stage("Publish ${tag} manifests") {
							buildManifest(conf, tag, release)
						}
					}
				} catch (err) {
					notifyFailure(labels, tag)
					throw err
				}
			}
		}
	}
	if (!branches) {
		error("Unknown TARGET: ${selected}")
	}
	parallel branches
}
